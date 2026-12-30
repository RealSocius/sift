use std::{collections::{HashMap, HashSet}, fs, mem::discriminant, path::Path};

use crate::{
    calculator, favorites::Favorites, git::Checkout, matching::{fold, is_confident, is_exact, is_typo, FileQuery, Query}, usage::History,
};

/// An app, a folder or a file.
#[derive(Clone, Debug, PartialEq)]
pub struct Item {
    /// Name as Finder shows it.
    pub name: String,
    pub path: String,
    pub is_folder: bool,
    /// Where it belongs if it is in a Git repository.
    pub checkout: Option<Checkout>,
}

/// A page of the system's settings.
#[derive(Clone, Debug, PartialEq)]
pub struct SettingsPage {
    pub name: String,
    /// What it is called in other languages the user may search in.
    pub other_names: Vec<String>,
    pub path: String,
}

/// Something the launcher itself or a plugin can do.
#[derive(Clone, Debug, PartialEq)]
pub struct Command {
    pub name: String,
    /// What else finds it, such as the name of its plugin.
    pub other_names: Vec<String>,
    pub id: String,
}

#[derive(Clone, Debug, PartialEq)]
pub enum SearchResult {
    Calculation { value: String },
    App { app: Item },
    Command { command: Command },
    Setting { page: SettingsPage },
    Folder { folder: Item },
    File { file: Item },
    /// Look for what was typed on the web.
    WebSearch,
}

impl SearchResult {
    /// `None` for a calculation and a web search.
    pub(crate) fn path(&self) -> Option<&str> {
        match self {
            Self::Calculation { .. } | Self::WebSearch => None,
            Self::App { app: item } | Self::Folder { folder: item } | Self::File { file: item } => Some(&item.path),
            Self::Setting { page } => Some(&page.path),
            Self::Command { command } => Some(&command.id),
        }
    }
}

/// What to show before the user types.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Start {
    pub favorites: Vec<SearchResult>,
    pub recent: Vec<SearchResult>,
}

/// Holds apps and usage history in memory and answers queries. Times are
/// Unix seconds, passed in so that ranking can be tested.
#[derive(Default)]
pub struct Engine {
    apps: Vec<Item>,
    settings: Vec<SettingsPage>,
    commands: Vec<Command>,
    /// Extensions of folders that count as files, such as `numbers`.
    packages: HashSet<String>,
    offers_web_search: bool,
    history: History,
    favorites: Favorites,
}

impl Engine {
    /// Keeps usage history and favorites in the SQLite database at `path`.
    pub fn with_history(path: &Path) -> rusqlite::Result<Self> {
        Ok(Self { history: History::open(path)?, favorites: Favorites::open(path)?, ..Self::default() })
    }

    pub fn set_apps(&mut self, apps: Vec<Item>) {
        self.apps = apps;
    }

    pub fn set_settings(&mut self, pages: Vec<SettingsPage>) {
        self.settings = pages;
    }

    pub fn set_commands(&mut self, commands: Vec<Command>) {
        self.commands = commands;
    }

    /// Replaces the extensions of folders that count as files.
    pub fn set_packages(&mut self, extensions: HashSet<String>) {
        self.packages = extensions;
    }

    /// Whether `search` also offers to look on the web.
    pub fn set_offers_web_search(&mut self, offers: bool) {
        self.offers_web_search = offers;
    }

    /// Paths, or the ids of commands, in the order they were added.
    pub fn favorites(&self) -> &[String] {
        self.favorites.ids()
    }

    /// Adds a path or the id of a command, or removes it if it is a favorite
    /// already. If there is no room, it takes the place of one that no longer
    /// exists. Returns false if all still do.
    pub fn toggle_favorite(&mut self, id: &str) -> rusqlite::Result<bool> {
        if self.favorites.is_full() && !self.favorites().iter().any(|favorite| favorite == id) {
            // Nobody can remove these by hand, because `start` leaves them out.
            let gone = self.favorites().iter().find(|id| self.find(id).is_none() && !Path::new(id).exists()).cloned();
            if let Some(gone) = gone {
                self.favorites.toggle(&gone)?;
            }
        }
        self.favorites.toggle(id)
    }

    /// Favorites, then the last few things the user opened, at most `limit` in all.
    /// Leaves out what no longer exists.
    pub fn start(&self, limit: usize) -> Start {
        const MAX_RECENT: usize = 3;
        let favorites: Vec<SearchResult> =
            self.favorites().iter().filter_map(|id| self.find(id)).take(limit).collect();
        let recent = self
            .history
            .most_recent()
            .into_iter()
            .filter(|path| !self.favorites().iter().any(|favorite| favorite == path))
            .filter_map(|path| self.find(path))
            .take(MAX_RECENT.min(limit - favorites.len()))
            .collect();
        Start { favorites, recent }
    }

    /// What has this path or id, if it still exists.
    fn find(&self, id: &str) -> Option<SearchResult> {
        if let Some(app) = self.apps.iter().find(|app| app.path == id) {
            return Some(SearchResult::App { app: app.clone() });
        }
        if let Some(page) = self.settings.iter().find(|page| page.path == id) {
            return Some(SearchResult::Setting { page: page.clone() });
        }
        if let Some(command) = self.commands.iter().find(|command| command.id == id) {
            return Some(SearchResult::Command { command: command.clone() });
        }
        let path = Path::new(id);
        let is_directory = fs::metadata(path).ok()?.is_dir();
        let name = path.file_name()?.to_str()?.to_owned();
        let extension = path.extension().and_then(|extension| extension.to_str()).unwrap_or_default();
        match extension {
            // Not in `apps` until the first scan is done.
            "app" if is_directory => {
                let name = name.trim_end_matches(".app").to_owned();
                return Some(SearchResult::App { app: Item { name, path: id.to_owned(), is_folder: false, checkout: None } });
            }
            // A page of the settings. Its name isn't known until those are read.
            "appex" if is_directory => return None,
            _ => {}
        }
        let is_folder = is_directory && !self.packages.contains(extension);
        let item = Item { name, path: id.to_owned(), is_folder, checkout: Checkout::containing(path) };
        Some(if is_folder { SearchResult::Folder { folder: item } } else { SearchResult::File { file: item } })
    }

    /// Notes that the user opened what has this path or id after typing
    /// `query`.
    pub fn record_use(&mut self, path: &str, query: &str, now: i64) -> rusqlite::Result<()> {
        self.history.record(path, now)?;
        self.history.record_choice(query, path, now)
    }

    pub fn clear_history(&mut self) -> rusqlite::Result<()> {
        self.history.clear()
    }

    /// Paths and ids of everything the user has opened.
    pub fn opened(&self) -> Vec<String> {
        self.history.paths().map(str::to_owned).collect()
    }

    /// A calculation, then apps, commands, settings, folders and files, each group with its best
    /// first and at most `limit` results in all. What the user keeps picking
    /// for this very search leads, along with its group. `files` are candidates found
    /// by the caller; those that don't match `input` are dropped, so leftovers
    /// from an earlier query are fine. A web search is among
    /// the first five, and leads if nothing else is likely to be what the user means.
    pub fn search(&self, input: &str, files: &[Item], limit: usize, now: i64) -> Vec<SearchResult> {
        let calculation = calculator::evaluate(input).map(|value| SearchResult::Calculation {
            value: calculator::format(value),
        });

        let offers_web_search = self.offers_web_search && limit > 0 && !input.trim().is_empty();
        let limit = limit - usize::from(offers_web_search);
        let mut query = Query::new(input);
        let typed = fold(input.trim());
        let mut apps = Vec::new();
        for app in &self.apps {
            if let Some(score) = score_app(&mut query, app) {
                apps.push((score + self.history.boost(&app.path, now), app));
            }
        }
        let mut settings: Vec<(f64, &SettingsPage)> = self
            .settings
            .iter()
            .filter_map(|page| {
                let names = std::iter::once(&page.name).chain(&page.other_names);
                let score = names.filter_map(|name| query.score_setting(name)).max_by(f64::total_cmp)?;
                Some((score + self.history.boost(&page.path, now), page))
            })
            .collect();
        settings.sort_by(|(a_score, a), (b_score, b)| b_score.total_cmp(a_score).then_with(|| a.name.cmp(&b.name)));
        let mut commands: Vec<(f64, &Command)> = self
            .commands
            .iter()
            .filter_map(|command| {
                let names = std::iter::once(&command.name).chain(&command.other_names);
                let score = names.filter_map(|name| query.score_setting(name)).max_by(f64::total_cmp)?;
                Some((score + self.history.boost(&command.id, now), command))
            })
            .collect();
        commands.sort_by(|(a_score, a), (b_score, b)| b_score.total_cmp(a_score).then_with(|| a.name.cmp(&b.name)));
        let mut files_lead = false;
        let mut found = score_files(files, &typed, |query, name| query.score(name));
        // Guesses only help if nothing else fits.
        let is_sure = calculation.is_some()
            || !settings.is_empty()
            || !commands.is_empty()
            || apps.iter().any(|(score, _)| is_confident(*score));
        let is_file_meant = || found.iter().any(|(_, file)| file_query(file, &typed).means(&fold(&file.name)));
        let is_app_meant = || apps.iter().any(|(_, app)| app_names(app).any(|name| query.means(name)));
        let mut is_meant = is_sure || is_app_meant() || is_file_meant();
        if found.is_empty() && !is_sure {
            found = score_files(files, &typed, |query, name| query.guess()?.score(name));
            // Otherwise vaguely similar folders would stand above the file that was meant.
            let has_typo = |is_folder| found.iter().any(|(score, file)| file.is_folder == is_folder && is_typo(*score));
            files_lead = has_typo(false) && !has_typo(true);
        }
        for (score, file) in &mut found {
            *score += self.history.boost(&file.path, now);
        }
        let (mut folders, mut documents): (Vec<_>, Vec<_>) = found.into_iter().partition(|(_, file)| file.is_folder);
        for group in [&mut apps, &mut folders, &mut documents] {
            sort(group);
        }
        for group in [&mut folders, &mut documents] {
            move_repeats_back(group, input);
        }

        // Apps lead even if a file matches better, so the top stays still when
        // files arrive late. The exception is a mere guess at an app's name.
        let best = |group: &[(f64, &Item)]| group.first().map_or(0.0, |(score, _)| *score);
        let confident = apps.iter().take_while(|(score, _)| is_confident(*score)).count();
        let best_setting = settings.first().map_or(0.0, |(score, _)| *score);
        let best_command = commands.first().map_or(0.0, |(score, _)| *score);
        let best_other = best(&folders).max(best(&documents)).max(best_setting).max(best_command);
        let apps_lead = confident > 0 || best(&apps) >= best_other;
        // "bluetooth" means that page, not Bluetooth File Exchange.
        let settings_lead = is_exact(best_setting) && !is_exact(best(&apps));
        // Beside a confident match, guesses only fill space nothing else needs.
        let wanted = if apps_lead && confident == 0 { apps.len() } else { confident };

        let favorite = self.history.favorite(input, now);
        let is_favorite = |path: &str| favorite == Some(path);
        let app_pinned = pin(&mut apps, |app| is_favorite(&app.path));
        pin(&mut settings, |page| is_favorite(&page.path));
        pin(&mut commands, |command| is_favorite(&command.id));
        pin(&mut folders, |folder| is_favorite(&folder.path));
        pin(&mut documents, |file| is_favorite(&file.path));
        let wanted = wanted.max(usize::from(app_pinned));

        let limit = limit - usize::from(calculation.is_some()).min(limit);
        const MAX_SETTINGS: usize = 2;
        settings.truncate(MAX_SETTINGS.min(limit));
        let limit = limit - settings.len();
        const MAX_COMMANDS: usize = 3;
        commands.truncate(MAX_COMMANDS.min(limit));
        let limit = limit - commands.len();
        let [app_count, folder_count, file_count] =
            share(limit, [wanted, folders.len(), documents.len()], apps.len());
        let apps = apps.into_iter().take(app_count).map(|(_, app)| SearchResult::App { app: app.clone() });
        let commands =
            commands.into_iter().map(|(_, command)| SearchResult::Command { command: command.clone() });
        let settings = settings.into_iter().map(|(_, page)| SearchResult::Setting { page: page.clone() });
        let folders =
            folders.into_iter().take(folder_count).map(|(_, folder)| SearchResult::Folder { folder: folder.clone() });
        let documents =
            documents.into_iter().take(file_count).map(|(_, file)| SearchResult::File { file: file.clone() });
        let others: Vec<SearchResult> =
            if files_lead { documents.chain(folders).collect() } else { folders.chain(documents).collect() };
        let mut results: Vec<SearchResult> = if !apps_lead {
            commands.chain(settings).chain(others).chain(apps).collect()
        } else if settings_lead {
            settings.chain(apps).chain(commands).chain(others).collect()
        } else {
            apps.chain(commands).chain(settings).chain(others).collect()
        };
        if let Some(group) = results.iter().find(|result| result.path().is_some_and(is_favorite)).map(discriminant) {
            results.sort_by_key(|result| discriminant(result) != group);
            is_meant = true;
        }
        let mut results: Vec<SearchResult> = calculation.into_iter().chain(results).collect();
        if offers_web_search {
            results.insert(if is_meant { web_search_place(&results) } else { 0 }, SearchResult::WebSearch);
        }
        results
    }
}

/// Where a web search is always in sight among `results` without leading: as low
/// as possible in the first five, but between two groups if one ends there.
fn web_search_place(results: &[SearchResult]) -> usize {
    const LOWEST: usize = 4;
    if results.len() <= LOWEST {
        return results.len();
    }
    let is_between_groups = |&place: &usize| discriminant(&results[place - 1]) != discriminant(&results[place]);
    (1..=LOWEST).rev().find(is_between_groups).unwrap_or(LOWEST)
}

/// `score` gets names prepared for matching, as `typed` must be.
fn score_files<'a>(files: &'a [Item], typed: &str, score: impl Fn(FileQuery, &str) -> Option<f64>) -> Vec<(f64, &'a Item)> {
    files
        .iter()
        .filter_map(|file| Some((score(file_query(file, typed), &fold(&file.name))?, file)))
        .collect()
}

fn file_query<'a>(file: &Item, typed: &'a str) -> FileQuery<'a> {
    let checkout = file.checkout.as_ref().map(Checkout::names);
    FileQuery::new(typed, checkout.as_deref())
}

/// Moves the item that `is_pinned` accepts to the front. Returns whether there
/// is one.
fn pin<T>(group: &mut [(f64, &T)], is_pinned: impl Fn(&T) -> bool) -> bool {
    let Some(index) = group.iter().position(|(_, item)| is_pinned(item)) else { return false };
    group[..=index].rotate_right(1);
    true
}

/// How many apps, folders and files to show. Each group gets up to its usual
/// share, and what is left goes to whichever has more, in that order. Apps
/// beyond those `found`, up to `all_apps`, come last.
fn share(limit: usize, found: [usize; 3], all_apps: usize) -> [usize; 3] {
    const USUAL: [usize; 3] = [4, 2, 3];
    let mut left = limit;
    let mut shown = [0; 3];
    for most in [USUAL, found] {
        for i in 0..3 {
            let more = (found[i].min(most[i]) - shown[i]).min(left);
            shown[i] += more;
            left -= more;
        }
    }
    shown[0] += (all_apps - shown[0]).min(left);
    shown
}

fn sort(group: &mut [(f64, &Item)]) {
    group.sort_by(|(a_score, a), (b_score, b)| {
        b_score
            .total_cmp(a_score)
            .then_with(|| a.name.chars().count().cmp(&b.name.chars().count()))
            .then_with(|| a.name.cmp(&b.name))
            .then_with(|| is_in_worktree(a).cmp(&is_in_worktree(b)))
            // Files closer to the home folder first.
            .then_with(|| a.path.len().cmp(&b.path.len()))
            .then_with(|| a.path.cmp(&b.path))
    });
}

fn is_in_worktree(item: &Item) -> bool {
    item.checkout.as_ref().is_some_and(Checkout::is_worktree)
}

/// Keeps many copies of one name, such as in several checkouts of a project,
/// from pushing everything else out: all but the best two go to the back. A
/// name typed in full is wanted, so its copies stay.
fn move_repeats_back(group: &mut Vec<(f64, &Item)>, input: &str) {
    const KEPT: usize = 2;
    let wanted = input.trim().to_lowercase();
    let mut seen: HashMap<String, usize> = HashMap::new();
    let (mut kept, repeats): (Vec<_>, Vec<_>) = group.drain(..).partition(|(_, item)| {
        let name = item.name.to_lowercase();
        if name == wanted {
            return true;
        }
        let count = seen.entry(name).or_default();
        *count += 1;
        *count <= KEPT
    });
    kept.extend(repeats);
    *group = kept;
}

fn score_app(query: &mut Query, app: &Item) -> Option<f64> {
    app_names(app).filter_map(|name| query.score(name)).max_by(f64::total_cmp)
}

/// Its name and the bundle's file name, so "calendar" works on a Mac whose
/// language calls the app something else.
fn app_names(app: &Item) -> impl Iterator<Item = &str> {
    let stem = Path::new(&app.path).file_stem().and_then(|stem| stem.to_str()).filter(|stem| *stem != app.name);
    std::iter::once(app.name.as_str()).chain(stem)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::index::tests::Disk;

    fn item(name: &str, path: &str) -> Item {
        Item { name: name.into(), path: path.into(), is_folder: false, checkout: None }
    }

    fn folder(name: &str, path: &str) -> Item {
        Item { is_folder: true, ..item(name, path) }
    }

    fn app_path(name: &str) -> String {
        format!("/Applications/{name}.app")
    }

    fn engine(names: &[&str]) -> Engine {
        let mut engine = Engine::default();
        engine.set_apps(names.iter().map(|name| item(name, &app_path(name))).collect());
        engine
    }

    fn top_with_files(engine: &Engine, query: &str, files: &[Item]) -> Option<String> {
        engine.search(query, files, 5, 0).into_iter().next().map(|result| match result {
            SearchResult::Calculation { value } => value,
            SearchResult::App { app } => app.name,
            SearchResult::Setting { page } => page.name,
            SearchResult::Command { command } => command.name,
            SearchResult::Folder { folder } => folder.path,
            SearchResult::File { file } => file.path,
            SearchResult::WebSearch => "web".into(),
        })
    }

    fn top(engine: &Engine, query: &str) -> Option<String> {
        top_with_files(engine, query, &[])
    }

    #[test]
    fn answers_basic_queries() {
        let engine = engine(&["Safari", "Finder", "Visual Studio Code", "Mail", "Calendar"]);
        assert_eq!(top(&engine, "code").as_deref(), Some("Visual Studio Code"));
        assert_eq!(top(&engine, "safa").as_deref(), Some("Safari"));
        assert_eq!(top(&engine, "finder").as_deref(), Some("Finder"));
        assert_eq!(top(&engine, "120 / 4").as_deref(), Some("30"));
        assert_eq!(top(&engine, "   "), None);
    }

    #[test]
    fn matches_file_name_of_localized_app() {
        let mut engine = Engine::default();
        engine.set_apps(vec![item("Kalender", "/System/Applications/Calendar.app")]);
        assert_eq!(top(&engine, "calendar").as_deref(), Some("Kalender"));
    }

    #[test]
    fn respects_limit_and_prefers_shorter_names() {
        let engine = engine(&["Notes Helper", "Notes", "Notes Pro"]);
        assert_eq!(engine.search("note", &[], 2, 0).len(), 2);
        assert_eq!(top(&engine, "note").as_deref(), Some("Notes"));
    }

    #[test]
    fn usage_reorders_similar_matches() {
        let mut engine = engine(&["Notes", "Notion", "Keynote"]);
        assert_eq!(top(&engine, "not").as_deref(), Some("Notes"));
        engine.record_use(&app_path("Notion"), "", 0).unwrap();
        assert_eq!(top(&engine, "not").as_deref(), Some("Notion"));
        // An exact name still wins.
        assert_eq!(top(&engine, "notes").as_deref(), Some("Notes"));
    }

    #[test]
    fn mixes_files_with_apps() {
        let engine = engine(&["Mail"]);
        let files = [item("main.rs", "/u/deep/er/main.rs"), item("main.rs", "/u/main.rs"), item("other", "/u/other")];
        assert_eq!(top_with_files(&engine, "mai", &files).as_deref(), Some("Mail"));
        assert_eq!(top_with_files(&engine, "main.rs", &files).as_deref(), Some("/u/main.rs"));
        assert_eq!(engine.search("main.rs", &files, 5, 0).len(), 2);
    }

    /// Names of the results, with the group as a prefix.
    fn listed(engine: &Engine, query: &str, files: &[Item], limit: usize) -> Vec<String> {
        let line = |result| match result {
            SearchResult::Calculation { value } => format!("={value}"),
            SearchResult::App { app } => format!("app {}", app.name),
            SearchResult::Setting { page } => format!("setting {}", page.name),
            SearchResult::Command { command } => format!("command {}", command.name),
            SearchResult::Folder { folder } => format!("folder {}", folder.name),
            SearchResult::File { file } => format!("file {}", file.name),
            SearchResult::WebSearch => "web".into(),
        };
        engine.search(query, files, limit, 0).into_iter().map(line).collect()
    }

    #[test]
    fn groups_apps_then_folders_then_files() {
        let mut engine = engine(&["Notes Pro", "Notes"]);
        let files = [item("note", "/u/note"), folder("notebook", "/u/notebook"), item("note.txt", "/u/note.txt")];
        let expected = ["app Notes", "app Notes Pro", "folder notebook", "file note", "file note.txt"];
        assert_eq!(listed(&engine, "note", &files, 9), expected);
        // Usage only counts within a group.
        for _ in 0..50 {
            engine.record_use("/u/note.txt", "", 0).unwrap();
        }
        assert_eq!(listed(&engine, "note", &files, 9)[..3], expected[..3]);
    }

    #[test]
    fn guessed_apps_come_after_better_files() {
        let mut engine = engine(&["Readdle Mail"]);
        let files = [folder("readme", "/u/readme")];
        assert_eq!(listed(&engine, "readm", &[], 9), ["app Readdle Mail"]);
        assert_eq!(listed(&engine, "readm", &files, 9), ["folder readme", "app Readdle Mail"]);
        // A guess the user keeps choosing isn't a guess any more.
        engine.set_apps(vec![item("Visual Studio Code", &app_path("Visual Studio Code"))]);
        let files = [item("vsc.json", "/u/vsc.json")];
        for _ in 0..20 {
            engine.record_use(&app_path("Visual Studio Code"), "", 0).unwrap();
        }
        assert_eq!(listed(&engine, "vsc", &files, 9)[0], "app Visual Studio Code");
    }

    #[test]
    fn repeated_picks_lead_for_that_search() {
        let mut engine = engine(&["Calendar", "Calculator", "Magical"]);
        let files = [folder("California", "/u/California"), item("cal.txt", "/u/cal.txt")];
        let before = listed(&engine, "cal", &files, 9);
        assert_eq!(before[0], "app Calendar");
        engine.record_use(&app_path("Calculator"), "cal", 0).unwrap();
        engine.record_use(&app_path("Calculator"), "Cal", 0).unwrap();
        assert_eq!(listed(&engine, "cal", &files, 9)[..2], ["app Calculator", "app Calendar"]);
        // A folder brings its group along, and nothing gets lost.
        for _ in 0..5 {
            engine.record_use("/u/California", "cal", 0).unwrap();
        }
        let after = listed(&engine, "cal", &files, 9);
        assert_eq!(after[..2], ["folder California", "app Calculator"]);
        assert_eq!(after.len(), before.len());
        // Before Spotlight has found it, everything else stays in place.
        assert_eq!(listed(&engine, "cal", &[], 9)[0], "app Calculator");
        // Even a guess leads once it is a habit, and a calculation still comes first.
        for _ in 0..2 {
            engine.record_use(&app_path("Magical"), "mgcl", 0).unwrap();
            engine.record_use("/u/2*3.txt", "2*3", 0).unwrap();
        }
        assert_eq!(listed(&engine, "mgcl", &[item("mgcl.txt", "/u/mgcl.txt")], 9)[0], "app Magical");
        assert_eq!(listed(&engine, "2*3", &[item("2*3.txt", "/u/2*3.txt")], 9), ["=6", "file 2*3.txt"]);
    }

    #[test]
    fn web_search_leads_only_if_nothing_else_is_meant() {
        let mut engine = engine(&["Safari", "Visual Studio Code", "BetterDisplay", "Kindle"]);
        engine.set_commands(vec![clipboard_command()]);
        assert!(!listed(&engine, "weather berlin", &[], 9).contains(&"web".to_string()));
        engine.set_offers_web_search(true);
        let files = [item("package.json", "/package.json"), item("old-weatherman.txt", "/old-weatherman.txt")];
        for query in ["safa", "sfaari", "vsc", "clipb", "2+2", "package", "json package"] {
            let listed = listed(&engine, query, &files, 9);
            assert_eq!(listed.last().unwrap(), "web", "{query}");
            assert!(listed.len() > 1, "{query}");
        }
        for query in ["wetter", "weatherman", "kino", "how to center a div", "weather berlin", "atherman", "x"] {
            assert_eq!(listed(&engine, query, &files, 9)[0], "web", "{query}");
        }
        // The name of a repository doesn't make up for a file that merely contains the rest.
        let checkout = Checkout { repository: "sift".into(), worktree: None, root: "/sift".into() };
        let in_sift = |name: &str| Item { checkout: Some(checkout.clone()), ..item(name, &format!("/sift/{name}")) };
        let files = [in_sift("README.md"), in_sift("old-weather.txt")];
        assert_eq!(listed(&engine, "sift readme", &files, 9), ["file README.md", "web"]);
        assert_eq!(listed(&engine, "sift weather", &files, 9), ["web", "file old-weather.txt"]);
        // It takes a place of its own, and never shows for nothing.
        assert_eq!(listed(&engine, "s", &[], 1), ["web"]);
        assert_eq!(engine.search("s", &[], 0, 0), []);
        assert_eq!(engine.search("  ", &[], 9, 0), []);
        // What the user keeps picking is meant.
        for _ in 0..2 {
            engine.record_use(&app_path("Kindle"), "kino", 0).unwrap();
        }
        assert_eq!(listed(&engine, "kino", &[], 9), ["app Kindle", "web"]);
    }

    #[test]
    fn web_search_is_always_in_the_first_five() {
        let names = ["Note 1", "Note 2", "Note 3", "Note 4", "Note 5", "Note 6"];
        let files = [folder("notebook", "/notebook"), item("note.txt", "/note.txt"), item("notes.md", "/notes.md")];
        let place = |apps: usize, files: &[Item]| {
            let mut engine = engine(&names[..apps]);
            engine.set_offers_web_search(true);
            let listed = listed(&engine, "note", files, 9);
            assert_eq!(listed.len(), (apps + files.len() + 1).min(9));
            listed.iter().position(|name| name == "web").unwrap() + 1
        };
        // Last if there is little else.
        assert_eq!(place(1, &[]), 2);
        assert_eq!(place(1, &files), 5);
        // Between two groups.
        assert_eq!(place(2, &files), 4);
        assert_eq!(place(4, &files), 5);
        // Inside a group that has no end in time.
        assert_eq!(place(6, &[]), 5);
        assert_eq!(place(6, &files), 5);
    }

    #[test]
    fn repeated_names_go_to_the_back() {
        let engine = Engine::default();
        let mut files: Vec<Item> = (0..5).map(|i| item("reads.ts", &format!("/u/{i}/reads.ts"))).collect();
        files.push(item("Reading list.txt", "/u/Reading list.txt"));
        let expected = ["file reads.ts", "file reads.ts", "file Reading list.txt", "file reads.ts"];
        assert_eq!(listed(&engine, "read", &files, 4), expected);
        // Typed in full, every copy counts.
        files.push(item("reads.ts.bak", "/u/reads.ts.bak"));
        assert_eq!(listed(&engine, "Reads.ts", &files, 6)[..5], ["file reads.ts"; 5]);
    }

    #[test]
    fn finds_settings_in_any_language() {
        let mut engine = engine(&["Keyboard Maestro", "Sound Studio", "Tasks"]);
        let page = |name: &str, other: &str| SettingsPage {
            name: name.into(),
            other_names: vec![other.into()],
            path: format!("/S/{name}.appex"),
        };
        engine.set_settings(vec![page("Keyboard", "Tastatur"), page("Sound", "Ton"), page("Wi-Fi", "WLAN")]);
        let files = [folder("keyboards", "/u/keyboards"), item("keyboard.txt", "/u/keyboard.txt")];
        let expected = ["app Keyboard Maestro", "setting Keyboard", "folder keyboards", "file keyboard.txt"];
        assert_eq!(listed(&engine, "keyb", &files, 9), expected);
        assert_eq!(listed(&engine, "tastatur", &[], 9), ["setting Keyboard"]);
        assert_eq!(listed(&engine, "wlan", &[], 9), ["setting Wi-Fi"]);
        assert_eq!(listed(&engine, "wifi", &[], 9), ["setting Wi-Fi"]);
        // The full name of a page beats an app that only starts with it.
        assert_eq!(listed(&engine, "keyboard", &[], 9), ["setting Keyboard", "app Keyboard Maestro"]);
        // One letter fits too many pages.
        assert_eq!(listed(&engine, "w", &[], 9), Vec::<String>::new());
    }

    fn clipboard_command() -> Command {
        Command { name: "Clipboard History".into(), other_names: vec![], id: "sift:clipboard-history".into() }
    }

    #[test]
    fn commands_leave_room_for_apps() {
        let mut engine = engine(&["GitHub Desktop", "GitKraken", "Git Tower", "GitUp"]);
        let command = |id: u8| Command { name: format!("Command {id}"), other_names: vec!["GitHub".into()], id: id.to_string() };
        engine.set_commands((0..6).map(command).collect());
        let listed = listed(&engine, "git", &[item("git.md", "/git.md")], 9);
        assert_eq!(listed.iter().filter(|name| name.starts_with("app ")).count(), 4);
        assert!(listed.contains(&"file git.md".to_string()));
    }

    #[test]
    fn finds_commands_by_plugin() {
        let mut engine = engine(&["Safari"]);
        let builds = Command { name: "Running Builds".into(), other_names: vec!["Pipelines".into()], id: "b".into() };
        engine.set_commands(vec![clipboard_command(), builds]);
        assert_eq!(listed(&engine, "pipe", &[], 9), ["command Running Builds"]);
        assert_eq!(listed(&engine, "builds", &[], 9), ["command Running Builds"]);
    }

    #[test]
    fn finds_commands() {
        let mut engine = engine(&["Clip Studio", "Safari"]);
        engine.set_commands(vec![clipboard_command()]);
        let first = |query| engine.search(query, &[], 9, 0).into_iter().next();
        let command = Some(SearchResult::Command { command: clipboard_command() });
        for query in ["clipb", "history", "Clipboard History"] {
            assert_eq!(first(query), command, "{query}");
        }
        // Apps come first if they match just as well.
        assert_eq!(engine.search("clip", &[], 9, 0).len(), 2);
        assert!(matches!(first("clip"), Some(SearchResult::App { .. })));
        assert_eq!(first("c").filter(|result| Some(result) == command.as_ref()), None);
    }

    #[test]
    fn starts_with_favorites_and_recent() {
        let mut engine = engine(&["Mail", "Notes", "Safari", "Music", "Maps"]);
        engine.set_commands(vec![clipboard_command()]);
        let opened = [app_path("Maps"), app_path("Mail"), app_path("Safari"), app_path("Notes"), app_path("Music")];
        for (time, path) in opened.iter().enumerate() {
            engine.record_use(path, "", time as i64).unwrap();
        }
        engine.record_use("/gone", "", 9).unwrap();
        for id in [app_path("Notes"), "sift:clipboard-history".into(), "/gone".into()] {
            assert!(engine.toggle_favorite(&id).unwrap());
        }
        let paths = |results: Vec<SearchResult>| -> Vec<String> {
            results.iter().map(|result| result.path().unwrap().to_owned()).collect()
        };
        let start = engine.start(9);
        assert_eq!(paths(start.favorites), [app_path("Notes"), "sift:clipboard-history".into()]);
        assert_eq!(paths(start.recent), [app_path("Music"), app_path("Safari"), app_path("Mail")]);
        assert_eq!(engine.start(3).recent.len(), 1);
        assert_eq!(engine.start(1).favorites.len(), 1);
        engine.clear_history().unwrap();
        let start = engine.start(9);
        assert_eq!((start.favorites.len(), start.recent.len()), (2, 0));
    }

    #[test]
    fn starts_with_the_right_kinds_before_the_first_scan() {
        let disk = Disk::new("start-kinds", &["Tool.app/x", "Page.appex/x", "Sheet.numbers/x", "Folder/x"]);
        let mut engine = Engine::default();
        engine.set_packages(HashSet::from(["numbers".to_owned()]));
        for name in ["Tool.app", "Page.appex", "Sheet.numbers", "Folder"] {
            assert!(engine.toggle_favorite(&disk.path(name)).unwrap());
        }
        let favorites = engine.start(9).favorites;
        assert!(matches!(&favorites[0], SearchResult::App { app } if app.name == "Tool"));
        assert!(matches!(&favorites[1], SearchResult::File { file } if file.name == "Sheet.numbers"));
        assert!(matches!(&favorites[2], SearchResult::Folder { folder } if folder.name == "Folder"));
        assert_eq!(favorites.len(), 3);
    }

    #[test]
    fn favorites_that_are_gone_make_room() {
        let disk = Disk::new("favorites-gone", &["1", "2", "3", "4", "5", "6", "7", "8", "new", "newer"]);
        let mut engine = Engine::default();
        for number in 1..=8 {
            assert!(engine.toggle_favorite(&disk.path(&number.to_string())).unwrap());
        }
        assert!(engine.toggle_favorite("/gone").unwrap());
        assert!(engine.toggle_favorite(&disk.path("new")).unwrap());
        assert!(!engine.favorites().contains(&"/gone".to_owned()));
        assert_eq!(engine.start(9).favorites.len(), 9);
        assert!(!engine.toggle_favorite(&disk.path("newer")).unwrap());
        // Removing one never costs another.
        assert!(engine.toggle_favorite(&disk.path("1")).unwrap());
        assert_eq!(engine.favorites().len(), 8);
    }

    #[test]
    fn main_checkout_leads_its_worktrees() {
        let file = |root: &str, worktree: Option<&str>| Item {
            checkout: Some(Checkout { repository: "app".into(), worktree: worktree.map(Into::into), root: root.into() }),
            ..item("notes.md", &format!("{root}/notes.md"))
        };
        let files = [file("/one", Some("one")), file("/projects/app", None)];
        let results = Engine::default().search("notes", &files, 9, 0);
        assert_eq!(results[0].path(), Some("/projects/app/notes.md"));
    }

    #[test]
    fn typos_lead_vague_matches() {
        let item = |name: &str, is_folder| Item { name: name.into(), path: format!("/{name}"), is_folder, checkout: None };
        let files = [item("retry-failed-messenger-messages", true), item("README.md", false)];
        let mut engine = Engine::default();
        let paths = |engine: &Engine, files: &[Item]| -> Vec<String> {
            engine.search("raedme", files, 9, 0).iter().map(|result| result.path().unwrap().to_owned()).collect()
        };
        assert_eq!(paths(&engine, &files), ["/README.md", "/retry-failed-messenger-messages"]);
        // Unless the user keeps picking the vague one.
        for _ in 0..2 {
            engine.record_use("/retry-failed-messenger-messages", "raedme", 0).unwrap();
        }
        assert_eq!(paths(&engine, &files), ["/retry-failed-messenger-messages", "/README.md"]);
    }

    #[test]
    fn shares_the_list_between_groups() {
        assert_eq!(share(9, [20, 20, 20], 20), [4, 2, 3]);
        assert_eq!(share(9, [20, 0, 0], 20), [9, 0, 0]);
        assert_eq!(share(9, [1, 0, 20], 1), [1, 0, 8]);
        assert_eq!(share(9, [20, 1, 1], 20), [7, 1, 1]);
        assert_eq!(share(5, [20, 20, 20], 20), [4, 1, 0]);
        assert_eq!(share(0, [1, 1, 1], 1), [0, 0, 0]);
        // Guessed apps only fill what is left.
        assert_eq!(share(9, [1, 20, 20], 5), [1, 5, 3]);
        assert_eq!(share(9, [1, 1, 1], 5), [5, 1, 1]);
        let engine = engine(&["1+1 app"]);
        assert_eq!(listed(&engine, "1+1", &[], 1), ["=2"]);
        assert_eq!(listed(&engine, "1+1", &[], 2), ["=2", "app 1+1 app"]);
    }
}
