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
        // The clock can move backwards; never treat that as growth.
        let age = (now - self.last_used).max(0) as f64;
        self.score * 0.5_f64.powf(age / HALF_LIFE_SECS)
    }
}

/// Without a database, history lasts until the process exits.
#[derive(Default)]
pub(crate) struct History {
    items: HashMap<String, Usage>,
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
            ) WITHOUT ROWID",
        )?;
        let items = db
            .prepare("SELECT path, score, last_used FROM usage")?
            .query_map([], |row| {
                Ok((row.get(0)?, Usage { score: row.get(1)?, last_used: row.get(2)? }))
            })?
            .collect::<rusqlite::Result<_>>()?;
        Ok(Self { items, db: Some(db) })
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

    /// Forgets everything. If the database fails, nothing is forgotten.
    pub fn clear(&mut self) -> rusqlite::Result<()> {
        if let Some(db) = &self.db {
            // Without VACUUM the deleted paths would stay readable in the file.
            db.execute_batch("DELETE FROM usage; VACUUM")?;
        }
        self.items.clear();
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
        history.clear().unwrap();
        assert_eq!(history.boost("/secret-name", 0), 0.0);
        drop(history);
        assert_eq!(History::open(&path).unwrap().boost("/secret-name", 0), 0.0);
        let bytes = std::fs::read(&path).unwrap();
        assert!(!bytes.windows(11).any(|window| window == b"secret-name"));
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
