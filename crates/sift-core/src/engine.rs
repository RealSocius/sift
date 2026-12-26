use std::path::Path;

use crate::{calculator, matching::Query, usage::History};

/// An app or a file.
#[derive(Clone, Debug, PartialEq)]
pub struct Item {
    /// Name as Finder shows it.
    pub name: String,
    pub path: String,
}

#[derive(Clone, Debug, PartialEq)]
pub enum SearchResult {
    Calculation { value: String },
    App { app: Item },
    File { file: Item },
}

/// Holds apps and usage history in memory and answers queries. Times are
/// Unix seconds, passed in so that ranking can be tested.
#[derive(Default)]
pub struct Engine {
    apps: Vec<Item>,
    history: History,
}

impl Engine {
    /// Keeps usage history in the SQLite database at `path`.
    pub fn with_history(path: &Path) -> rusqlite::Result<Self> {
        Ok(Self { apps: Vec::new(), history: History::open(path)? })
    }

    pub fn set_apps(&mut self, apps: Vec<Item>) {
        self.apps = apps;
    }

    /// Notes that the user opened the app or file at `path`.
    pub fn record_use(&mut self, path: &str, now: i64) -> rusqlite::Result<()> {
        self.history.record(path, now)
    }

    pub fn clear_history(&mut self) -> rusqlite::Result<()> {
        self.history.clear()
    }

    /// Best results first, at most `limit`. `files` are candidates found by
    /// the caller; those that don't match `input` are dropped, so leftovers
    /// from an earlier query are fine.
    pub fn search(&self, input: &str, files: &[Item], limit: usize, now: i64) -> Vec<SearchResult> {
        let calculation = calculator::evaluate(input).map(|value| SearchResult::Calculation {
            value: calculator::format(value),
        });

        let mut query = Query::new(input);
        let mut matches: Vec<(f64, bool, &Item)> = Vec::new();
        for app in &self.apps {
            if let Some(score) = score_app(&mut query, app) {
                matches.push((score + self.history.boost(&app.path, now), false, app));
            }
        }
        for file in files {
            if let Some(score) = query.score_file(&file.name) {
                matches.push((score + self.history.boost(&file.path, now), true, file));
            }
        }
        matches.sort_by(|(a_score, _, a), (b_score, _, b)| {
            b_score
                .total_cmp(a_score)
                .then_with(|| a.name.chars().count().cmp(&b.name.chars().count()))
                .then_with(|| a.name.cmp(&b.name))
                // Files closer to the home folder first.
                .then_with(|| a.path.len().cmp(&b.path.len()))
                .then_with(|| a.path.cmp(&b.path))
        });

        calculation
            .into_iter()
            .chain(matches.into_iter().map(|(_, is_file, item)| {
                if is_file {
                    SearchResult::File { file: item.clone() }
                } else {
                    SearchResult::App { app: item.clone() }
                }
            }))
            .take(limit)
            .collect()
    }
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
        Item { name: name.into(), path: path.into() }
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
        engine.record_use(&app_path("Notion"), 0).unwrap();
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
}
