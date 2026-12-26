use std::path::Path;

use crate::{calculator, matching::Query};

#[derive(Clone, Debug, PartialEq)]
pub struct App {
    /// Localized name, as Finder shows it.
    pub name: String,
    pub path: String,
}

#[derive(Clone, Debug, PartialEq)]
pub enum SearchResult {
    Calculation { value: String },
    App { app: App },
}

/// Holds the candidates in memory and answers queries.
#[derive(Default)]
pub struct Engine {
    apps: Vec<App>,
}

impl Engine {
    pub fn set_apps(&mut self, apps: Vec<App>) {
        self.apps = apps;
    }

    /// Best results first, at most `limit`.
    pub fn search(&self, input: &str, limit: usize) -> Vec<SearchResult> {
        let calculation = calculator::evaluate(input).map(|value| SearchResult::Calculation {
            value: calculator::format(value),
        });

        let mut query = Query::new(input);
        let mut matches: Vec<(f64, &App)> = self
            .apps
            .iter()
            .filter_map(|app| Some((score(&mut query, app)?, app)))
            .collect();
        matches.sort_by(|(a_score, a), (b_score, b)| {
            b_score
                .total_cmp(a_score)
                .then_with(|| a.name.chars().count().cmp(&b.name.chars().count()))
                .then_with(|| a.name.cmp(&b.name))
                .then_with(|| a.path.cmp(&b.path))
        });

        calculation
            .into_iter()
            .chain(matches.into_iter().map(|(_, app)| SearchResult::App { app: app.clone() }))
            .take(limit)
            .collect()
    }
}

/// Also tries the bundle's file name, so "calendar" works on a Mac whose
/// language calls the app something else.
fn score(query: &mut Query, app: &App) -> Option<f64> {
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

    fn engine(names: &[&str]) -> Engine {
        let mut engine = Engine::default();
        engine.set_apps(
            names
                .iter()
                .map(|name| App {
                    name: name.to_string(),
                    path: format!("/Applications/{name}.app"),
                })
                .collect(),
        );
        engine
    }

    fn top(engine: &Engine, query: &str) -> Option<String> {
        engine.search(query, 5).into_iter().next().map(|result| match result {
            SearchResult::Calculation { value } => value,
            SearchResult::App { app } => app.name,
        })
    }

    #[test]
    fn answers_readme_examples() {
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
        engine.set_apps(vec![App {
            name: "Kalender".into(),
            path: "/System/Applications/Calendar.app".into(),
        }]);
        assert_eq!(top(&engine, "calendar").as_deref(), Some("Kalender"));
    }

    #[test]
    fn respects_limit_and_prefers_shorter_names() {
        let engine = engine(&["Notes Helper", "Notes", "Notes Pro"]);
        assert_eq!(engine.search("note", 2).len(), 2);
        assert_eq!(top(&engine, "note").as_deref(), Some("Notes"));
    }
}
