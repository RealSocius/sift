//! What the user wants to see before typing anything.

use std::path::Path;

use rusqlite::Connection;

/// As many as fit on the screen.
const MAX_FAVORITES: usize = 9;

/// Without a database, favorites last until the process exits.
#[derive(Default)]
pub(crate) struct Favorites {
    /// In the order they were added.
    ids: Vec<String>,
    database: Option<Connection>,
}

impl Favorites {
    /// `path` may be a database that is also used for something else.
    pub fn open(path: &Path) -> rusqlite::Result<Self> {
        let database = Connection::open(path)?;
        database.execute_batch(
            "CREATE TABLE IF NOT EXISTS favorite (position INTEGER PRIMARY KEY, id TEXT NOT NULL UNIQUE)",
        )?;
        let ids = database
            .prepare("SELECT id FROM favorite ORDER BY position")?
            .query_map([], |row| row.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        Ok(Self { ids, database: Some(database) })
    }

    pub fn ids(&self) -> &[String] {
        &self.ids
    }

    pub fn is_full(&self) -> bool {
        self.ids.len() >= MAX_FAVORITES
    }

    /// Adds `id`, or removes it if it is one already. Returns false if there
    /// is no room for more.
    pub fn toggle(&mut self, id: &str) -> rusqlite::Result<bool> {
        let position = self.ids.iter().position(|favorite| favorite == id);
        if position.is_none() && self.is_full() {
            return Ok(false);
        }
        let statement = match position {
            Some(_) => "DELETE FROM favorite WHERE id = ?1",
            None => "INSERT INTO favorite (id) VALUES (?1)",
        };
        if let Some(database) = &self.database {
            database.execute(statement, [id])?;
        }
        match position {
            Some(position) => drop(self.ids.remove(position)),
            None => self.ids.push(id.to_owned()),
        }
        Ok(true)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_the_order_and_survives_reopening() {
        let path = std::env::temp_dir().join(format!("sift-favorites-{}.db", std::process::id()));
        let _ = std::fs::remove_file(&path);
        let mut favorites = Favorites::open(&path).unwrap();
        for id in ["b", "a", "c", "a", "a"] {
            assert!(favorites.toggle(id).unwrap());
        }
        assert_eq!(favorites.ids(), ["b", "c", "a"]);
        assert_eq!(Favorites::open(&path).unwrap().ids(), ["b", "c", "a"]);
        std::fs::remove_file(path).unwrap();
    }

    #[test]
    fn refuses_more_than_fit() {
        let mut favorites = Favorites::default();
        for number in 0..MAX_FAVORITES {
            assert!(favorites.toggle(&number.to_string()).unwrap());
        }
        assert!(!favorites.toggle("one more").unwrap());
        assert!(favorites.toggle("0").unwrap());
        assert!(favorites.toggle("one more").unwrap());
    }
}
