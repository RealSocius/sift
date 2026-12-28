use std::{collections::{HashMap, HashSet}, mem::discriminant, path::Path};

use crate::{calculator, matching::{is_confident, is_exact, Query}, index::FileIndex, usage::History};

/// An app, a folder or a file.
#[derive(Clone, Debug, PartialEq)]
pub struct Item {
    /// Name as Finder shows it.
    pub name: String,
    pub path: String,
    pub is_folder: bool,
}

/// A page of the system's settings.
#[derive(Clone, Debug, PartialEq)]
pub struct SettingsPage {
    pub name: String,
    /// What it is called in other languages the user may search in.
    pub other_names: Vec<String>,
    pub path: String,
}

#[derive(Clone, Debug, PartialEq)]
pub enum SearchResult {
    Calculation { value: String },
    App { app: Item },
    Setting { page: SettingsPage },
    Folder { folder: Item },
    File { file: Item },
}

impl SearchResult {
    /// `None` for a calculation.
    pub(crate) fn path(&self) -> Option<&str> {
        match self {
            Self::Calculation { .. } => None,
            Self::App { app: item } | Self::Folder { folder: item } | Self::File { file: item } => Some(&item.path),
            Self::Setting { page } => Some(&page.path),
        }
    }
}

/// Holds apps and usage history in memory and answers queries. Times are
/// Unix seconds, passed in so that ranking can be tested.
#[derive(Default)]
pub struct Engine {
    apps: Vec<Item>,
    settings: Vec<SettingsPage>,
    history: History,
}

impl Engine {
    /// Keeps usage history in the SQLite database at `path`.
    pub fn with_history(path: &Path) -> rusqlite::Result<Self> {
        Ok(Self { history: History::open(path)?, ..Self::default() })
    }

    pub fn set_apps(&mut self, apps: Vec<Item>) {
        self.apps = apps;
    }

    pub fn set_settings(&mut self, pages: Vec<SettingsPage>) {
        self.settings = pages;
    }

    /// Notes that the user opened the app, page, folder or file at `path`
    /// after typing `query`.
    pub fn record_use(&mut self, path: &str, query: &str, now: i64) -> rusqlite::Result<()> {
        self.history.record(path, now)?;
        self.history.record_choice(query, path, now)
    }

    pub fn clear_history(&mut self) -> rusqlite::Result<()> {
        self.history.clear()
    }

    /// Like `search`, with the files from `index` and any others in `files`.
    pub fn search_index(
        &self, input: &str, index: &FileIndex, files: &[Item], limit: usize, now: i64,
    ) -> Vec<SearchResult> {
        /// Leaves room for usage to reorder them.
        const CANDIDATES: usize = 60;
        let mut found = index.search(input, CANDIDATES);
        // What the user opens may match too weakly to be among those.
        found.extend(self.history.paths().filter_map(|path| index.get(path)));
        found.extend_from_slice(files);
        let mut seen = HashSet::new();
        found.retain(|item| seen.insert(item.path.clone()));
        self.search(input, &found, limit, now)
    }

    /// A calculation, then apps, settings, folders and files, each group with its best
    /// first and at most `limit` results in all. What the user keeps picking
    /// for this very search leads, along with its group. `files` are candidates found
    /// by the caller; those that don't match `input` are dropped, so leftovers
    /// from an earlier query are fine.
    pub fn search(&self, input: &str, files: &[Item], limit: usize, now: i64) -> Vec<SearchResult> {
        let calculation = calculator::evaluate(input).map(|value| SearchResult::Calculation {
            value: calculator::format(value),
        });

        let mut query = Query::new(input);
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
        let mut folders = Vec::new();
        let mut documents = Vec::new();
        for file in files {
            if let Some(score) = query.score_file(&file.name) {
                let group = if file.is_folder { &mut folders } else { &mut documents };
                group.push((score + self.history.boost(&file.path, now), file));
            }
        }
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
        let apps_lead =
            confident > 0 || best(&apps) >= best(&folders).max(best(&documents)).max(best_setting);
        // "bluetooth" means that page, not Bluetooth File Exchange.
        let settings_lead = is_exact(best_setting) && !is_exact(best(&apps));
        // Beside a confident match, guesses only fill space nothing else needs.
        let wanted = if apps_lead && confident == 0 { apps.len() } else { confident };

        let favorite = self.history.favorite(input, now);
        let is_favorite = |path: &str| favorite == Some(path);
        let app_pinned = pin(&mut apps, |app| is_favorite(&app.path));
        pin(&mut settings, |page| is_favorite(&page.path));
        pin(&mut folders, |folder| is_favorite(&folder.path));
        pin(&mut documents, |file| is_favorite(&file.path));
        let wanted = wanted.max(usize::from(app_pinned));

        let limit = limit - usize::from(calculation.is_some()).min(limit);
        const MAX_SETTINGS: usize = 2;
        settings.truncate(MAX_SETTINGS.min(limit));
        let limit = limit - settings.len();
        let [app_count, folder_count, file_count] =
            share(limit, [wanted, folders.len(), documents.len()], apps.len());
        let apps = apps.into_iter().take(app_count).map(|(_, app)| SearchResult::App { app: app.clone() });
        let settings = settings.into_iter().map(|(_, page)| SearchResult::Setting { page: page.clone() });
        let others = folders
            .into_iter()
            .take(folder_count)
            .map(|(_, folder)| SearchResult::Folder { folder: folder.clone() })
            .chain(documents.into_iter().take(file_count).map(|(_, file)| SearchResult::File { file: file.clone() }));
        let mut results: Vec<SearchResult> = if !apps_lead {
            settings.chain(others).chain(apps).collect()
        } else if settings_lead {
            settings.chain(apps).chain(others).collect()
        } else {
            apps.chain(settings).chain(others).collect()
        };
        if let Some(group) = results.iter().find(|result| result.path().is_some_and(is_favorite)).map(discriminant) {
            results.sort_by_key(|result| discriminant(result) != group);
        }
        calculation.into_iter().chain(results).collect()
    }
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
            // Files closer to the home folder first.
            .then_with(|| a.path.len().cmp(&b.path.len()))
            .then_with(|| a.path.cmp(&b.path))
    });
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

/// Also tries the bundle's file name, so "calendar" works on a Mac whose
/// language calls the app something else.
fn score_app(query: &mut Query, app: &Item) -> Option<f64> {
    let by_name = query.score(&app.name);
    let by_file = Path::new(&app.path)
        .file_stem()
        .and_then(|stem| stem.to_str())
        .filter(|stem| *stem != app.name)
        .and_then(|stem| query.score(stem));
    match (by_name, by_file) {
        (Some(a), Some(b)) => Some(a.max(b)),
        (a, b) => a.or(b),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn item(name: &str, path: &str) -> Item {
        Item { name: name.into(), path: path.into(), is_folder: false }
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
            SearchResult::Folder { folder } => folder.path,
            SearchResult::File { file } => file.path,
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
            SearchResult::Folder { folder } => format!("folder {}", folder.name),
            SearchResult::File { file } => format!("file {}", file.name),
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
