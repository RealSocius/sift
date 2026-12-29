//! Remembers what the user opens, to rank it higher next time.
//!
//! Each item has one decaying score instead of a log of every launch: a use
//! adds 1, and the total halves every `HALF_LIFE`. That covers frequency and
//! recency together.

use std::{collections::HashMap, path::Path};

use rusqlite::Connection;

const HALF_LIFE_SECS: f64 = 14.0 * 24.0 * 3600.0;

/// Enough to lift a favourite past the next text-match band, never past an
/// exact match.
pub(crate) const MAX_BOOST: f64 = 250.0;

/// Score at which an item gets half of `MAX_BOOST`.
const HALF_BOOST_SCORE: f64 = 3.0;

#[derive(Clone, Copy)]
struct Usage {
    score: f64,
    last_used: i64,
}

impl Usage {
    fn score_at(self, now: i64) -> f64 {
        self.faded(now, HALF_LIFE_SECS)
    }

    fn faded(self, now: i64, half_life: f64) -> f64 {
        // The clock can move backwards; never treat that as growth.
        let age = (now - self.last_used).max(0) as f64;
        self.score * 0.5_f64.powf(age / half_life)
    }
}

/// Choices for a search fade slower than plain usage: some searches are rare.
const CHOICE_HALF_LIFE_SECS: f64 = 60.0 * 24.0 * 3600.0;

/// Keeps an old habit from taking dozens of picks to replace.
const MAX_CHOICE_SCORE: f64 = 8.0;

/// Reached with the second pick.
const FAVORITE_SCORE: f64 = 1.5;

/// How far ahead of the runner-up a favorite must be. Going back and forth
/// between two items keeps them a factor of 2 apart, so neither wins.
const FAVORITE_LEAD: f64 = 2.2;

/// Choices older than this are deleted.
const CHOICE_LIFETIME_SECS: i64 = 365 * 24 * 3600;

/// Without a database, history lasts until the process exits.
#[derive(Default)]
pub(crate) struct History {
    items: HashMap<String, Usage>,
    /// What was picked for a search: by its text, then by path.
    choices: HashMap<String, HashMap<String, Usage>>,
    db: Option<Connection>,
}

impl History {
    pub fn open(path: &Path) -> rusqlite::Result<Self> {
        let db = Connection::open(path)?;
        db.execute_batch(
            "CREATE TABLE IF NOT EXISTS usage (
                path TEXT PRIMARY KEY,
                score REAL NOT NULL,
                last_used INTEGER NOT NULL
            ) WITHOUT ROWID;
            CREATE TABLE IF NOT EXISTS choice (
                query TEXT NOT NULL,
                path TEXT NOT NULL,
                score REAL NOT NULL,
                last_used INTEGER NOT NULL,
                PRIMARY KEY (query, path)
            ) WITHOUT ROWID",
        )?;
        let items = db
            .prepare("SELECT path, score, last_used FROM usage")?
            .query_map([], |row| {
                Ok((row.get(0)?, Usage { score: row.get(1)?, last_used: row.get(2)? }))
            })?
            .collect::<rusqlite::Result<_>>()?;
        let mut choices: HashMap<String, HashMap<String, Usage>> = HashMap::new();
        let mut statement = db.prepare("SELECT query, path, score, last_used FROM choice")?;
        let mut rows = statement.query([])?;
        while let Some(row) = rows.next()? {
            let usage = Usage { score: row.get(2)?, last_used: row.get(3)? };
            choices.entry(row.get(0)?).or_default().insert(row.get(1)?, usage);
        }
        drop(rows);
        drop(statement);
        Ok(Self { items, choices, db: Some(db) })
    }

    /// `now` is in Unix seconds. Counts for this session even if saving fails.
    pub fn record(&mut self, path: &str, now: i64) -> rusqlite::Result<()> {
        let previous = self.items.get(path).map_or(0.0, |usage| usage.score_at(now));
        let usage = Usage { score: previous + 1.0, last_used: now };
        self.items.insert(path.to_owned(), usage);
        if let Some(db) = &self.db {
            db.execute(
                "INSERT OR REPLACE INTO usage (path, score, last_used) VALUES (?1, ?2, ?3)",
                (path, usage.score, usage.last_used),
            )?;
        }
        Ok(())
    }

    /// Notes that the user picked `path` after typing `query`. Other choices for
    /// the same search lose half their weight, so new habits win quickly.
    pub fn record_choice(&mut self, query: &str, path: &str, now: i64) -> rusqlite::Result<()> {
        let query = normalized(query);
        if query.is_empty() {
            return Ok(());
        }
        let choices = self.choices.entry(query.clone()).or_default();
        choices.entry(path.to_owned()).or_insert(Usage { score: 0.0, last_used: now });
        for (other, usage) in choices.iter_mut() {
            let score = usage.faded(now, CHOICE_HALF_LIFE_SECS);
            let score = if other == path { (score + 1.0).min(MAX_CHOICE_SCORE) } else { score / 2.0 };
            *usage = Usage { score, last_used: now };
        }
        if let Some(db) = &mut self.db {
            let transaction = db.transaction()?;
            for (path, usage) in choices.iter() {
                transaction.execute(
                    "INSERT OR REPLACE INTO choice (query, path, score, last_used) VALUES (?1, ?2, ?3, ?4)",
                    (&query, path, usage.score, usage.last_used),
                )?;
            }
            transaction.execute("DELETE FROM choice WHERE last_used < ?1", [now - CHOICE_LIFETIME_SECS])?;
            transaction.commit()?;
        }
        Ok(())
    }

    /// Everything the user has opened.
    pub fn paths(&self) -> impl Iterator<Item = &str> {
        self.items.keys().map(String::as_str)
    }

    /// Everything the user has opened, most used first.
    pub fn most_used(&self, now: i64) -> Vec<&str> {
        let mut scores: Vec<(f64, &str)> =
            self.items.iter().map(|(path, usage)| (usage.score_at(now), path.as_str())).collect();
        scores.sort_by(|(a_score, a), (b_score, b)| b_score.total_cmp(a_score).then_with(|| a.cmp(b)));
        scores.into_iter().map(|(_, path)| path).collect()
    }

    /// The path the user clearly prefers for `query`, if there is one.
    pub fn favorite(&self, query: &str, now: i64) -> Option<&str> {
        let choices = self.choices.get(&normalized(query))?;
        let mut scores: Vec<(f64, &str)> = choices
            .iter()
            .map(|(path, usage)| (usage.faded(now, CHOICE_HALF_LIFE_SECS), path.as_str()))
            .collect();
        scores.sort_by(|a, b| b.0.total_cmp(&a.0));
        let (score, path) = *scores.first()?;
        let runner_up = scores.get(1).map_or(0.0, |(score, _)| *score);
        (score >= FAVORITE_SCORE && score > runner_up * FAVORITE_LEAD).then_some(path)
    }

    /// Forgets everything. If the database fails, nothing is forgotten.
    pub fn clear(&mut self) -> rusqlite::Result<()> {
        if let Some(db) = &self.db {
            // Without VACUUM the deleted paths would stay readable in the file.
            db.execute_batch("DELETE FROM usage; DELETE FROM choice; VACUUM")?;
        }
        self.items.clear();
        self.choices.clear();
        Ok(())
    }

    /// Between 0 and `MAX_BOOST`, flattening out as use grows.
    pub fn boost(&self, path: &str, now: i64) -> f64 {
        self.items.get(path).map_or(0.0, |usage| {
            let score = usage.score_at(now);
            MAX_BOOST * score / (score + HALF_BOOST_SCORE)
        })
    }
}

fn normalized(query: &str) -> String {
    query.trim().to_lowercase()
}

#[cfg(test)]
mod tests {
    use super::*;

    const DAY: i64 = 24 * 3600;

    #[test]
    fn boost_grows_with_use_and_fades_with_time() {
        let mut history = History::default();
        assert_eq!(history.boost("/a", 0), 0.0);
        history.record("/a", 0).unwrap();
        let once = history.boost("/a", 0);
        history.record("/a", 0).unwrap();
        let twice = history.boost("/a", 0);
        assert!(twice > once && once > 0.0);
        assert!((history.boost("/a", 14 * DAY) - once).abs() < 1e-9);
        assert_eq!(history.boost("/a", -DAY), twice);
        for _ in 0..1000 {
            history.record("/a", 0).unwrap();
        }
        assert!(history.boost("/a", 0) < MAX_BOOST);
    }

    #[test]
    fn clearing_forgets_everything() {
        let path = std::env::temp_dir().join(format!("sift-clear-{}.db", std::process::id()));
        let _ = std::fs::remove_file(&path);
        let mut history = History::open(&path).unwrap();
        history.record("/secret-name", 0).unwrap();
        for _ in 0..2 {
            history.record_choice("secret-query", "/secret-name", 0).unwrap();
        }
        assert!(history.favorite("secret-query", 0).is_some());
        history.clear().unwrap();
        assert_eq!(history.boost("/secret-name", 0), 0.0);
        assert_eq!(history.favorite("secret-query", 0), None);
        drop(history);
        assert_eq!(History::open(&path).unwrap().boost("/secret-name", 0), 0.0);
        let bytes = std::fs::read(&path).unwrap();
        assert!(!bytes.windows(11).any(|window| window == b"secret-name"));
        assert!(!bytes.windows(12).any(|window| window == b"secret-query"));
        std::fs::remove_file(&path).unwrap();
    }

    /// Picks `paths` in order for one search and returns the favorite.
    fn favorite_after(paths: &[&str]) -> Option<String> {
        let mut history = History::default();
        for (i, path) in paths.iter().enumerate() {
            history.record_choice("cal", path, i as i64 * DAY).unwrap();
        }
        history.favorite("cal", paths.len() as i64 * DAY).map(str::to_owned)
    }

    #[test]
    fn favorites_follow_habits() {
        assert_eq!(favorite_after(&["/a"]), None);
        assert_eq!(favorite_after(&["/a", "/a"]).as_deref(), Some("/a"));
        // One slip changes nothing once the habit is there.
        assert_eq!(favorite_after(&["/a", "/a", "/a", "/a", "/a", "/b"]).as_deref(), Some("/a"));
        // Going back and forth favors neither.
        assert_eq!(favorite_after(&["/a", "/b", "/a", "/b", "/a", "/b", "/a", "/b"]), None);
        // Even a long habit gives way within a few picks.
        let mut paths = vec!["/a"; 100];
        paths.extend(["/b"; 4]);
        assert_eq!(favorite_after(&paths).as_deref(), Some("/b"));
    }

    #[test]
    fn favorites_belong_to_one_search_and_fade() {
        let path = std::env::temp_dir().join(format!("sift-choice-{}.db", std::process::id()));
        let _ = std::fs::remove_file(&path);
        let mut history = History::open(&path).unwrap();
        for query in ["cal", " CAL ", "", ""] {
            history.record_choice(query, "/a", 0).unwrap();
        }
        drop(history);
        let mut history = History::open(&path).unwrap();
        assert_eq!(history.favorite("Cal", 0), Some("/a"));
        assert_eq!(history.favorite("ca", 0), None);
        assert_eq!(history.favorite("", 0), None);
        assert_eq!(history.favorite("cal", 100 * DAY), None);
        // A year later the old choice is gone from the file.
        history.record_choice("x", "/b", 400 * DAY).unwrap();
        drop(history);
        assert!(!History::open(&path).unwrap().choices.contains_key("cal"));
        std::fs::remove_file(&path).unwrap();
    }

    #[test]
    fn survives_reopening() {
        let path = std::env::temp_dir().join(format!("sift-usage-{}.db", std::process::id()));
        let _ = std::fs::remove_file(&path);
        History::open(&path).unwrap().record("/a", DAY).unwrap();
        let mut reopened = History::open(&path).unwrap();
        let once = reopened.boost("/a", DAY);
        assert!(once > 0.0);
        reopened.record("/a", DAY).unwrap();
        drop(reopened);
        assert!(History::open(&path).unwrap().boost("/a", DAY) > once);
        std::fs::remove_file(&path).unwrap();
    }
}
