//! Remembers what the user copied, newest first.

use std::path::Path;

use rusqlite::{Connection, OptionalExtension, Row};

use crate::matching::fold;

const LIFETIME_SECS: i64 = 30 * 24 * 3600;

/// Images take far more space than text.
const MAX_IMAGES: u32 = 200;

/// Only the start of a long text is searched and listed.
const SEARCHED_CHARS: usize = 10_000;
const LISTED_CHARS: u32 = 200;

#[derive(Clone, Debug, PartialEq)]
pub struct CopiedImage {
    pub png: Vec<u8>,
    /// A smaller version to show.
    pub thumbnail: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

#[derive(Clone, Debug, PartialEq)]
pub enum ClipboardContent {
    Text(String),
    Image(CopiedImage),
}

#[derive(Clone, Debug, PartialEq)]
pub enum ClipboardSummary {
    /// Only the start.
    Text(String),
    Image { width: u32, height: u32 },
}

#[derive(Clone, Debug, PartialEq)]
pub struct ClipboardEntry {
    pub id: i64,
    pub summary: ClipboardSummary,
    /// Name of the app it was copied in.
    pub source: Option<String>,
    pub copied_at: i64,
}

/// Times are Unix seconds. A higher id means copied or used later.
pub struct ClipboardHistory {
    database: Connection,
}

impl ClipboardHistory {
    /// Keeps the history in the SQLite database at `path`.
    pub fn open(path: &Path) -> rusqlite::Result<Self> {
        Self::with(Connection::open(path)?)
    }

    /// Lasts until the process exits.
    pub fn temporary() -> rusqlite::Result<Self> {
        Self::with(Connection::open_in_memory()?)
    }

    fn with(database: Connection) -> rusqlite::Result<Self> {
        // Overwrites what is deleted, because people copy secrets. The large
        // columns come last, so that a search doesn't read past them.
        database.execute_batch(
            "PRAGMA secure_delete = ON;
            CREATE TABLE IF NOT EXISTS entry (
                id INTEGER PRIMARY KEY,
                copied_at INTEGER NOT NULL,
                source TEXT,
                width INTEGER,
                height INTEGER,
                searched TEXT NOT NULL,
                thumbnail BLOB,
                text TEXT,
                image BLOB
            )",
        )?;
        Ok(Self { database })
    }

    /// Replaces an earlier copy of the same content.
    pub fn add(&mut self, content: &ClipboardContent, source: Option<&str>, now: i64) -> rusqlite::Result<()> {
        let (text, image) = match content {
            ClipboardContent::Text(text) => (Some(text), None),
            ClipboardContent::Image(image) => (None, Some(image)),
        };
        let transaction = self.database.transaction()?;
        transaction.execute(
            "DELETE FROM entry WHERE text = ?1 OR image = ?2",
            (text, image.map(|image| &image.png)),
        )?;
        transaction.execute(
            "INSERT INTO entry (id, copied_at, source, width, height, searched, thumbnail, text, image)
            VALUES ((SELECT IFNULL(MAX(id), 0) + 1 FROM entry), ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            (
                now,
                source,
                image.map(|image| image.width),
                image.map(|image| image.height),
                searched_text(content),
                image.map(|image| &image.thumbnail),
                text,
                image.map(|image| &image.png),
            ),
        )?;
        transaction.commit()?;
        self.remove_old(now)
    }

    /// Entries that contain `input`, ignoring case and accents; all for an
    /// empty one.
    pub fn search(&self, input: &str, limit: u32, now: i64) -> rusqlite::Result<Vec<ClipboardEntry>> {
        self.database
            .prepare(
                "SELECT id, copied_at, source, width, height, substr(text, 1, ?1) FROM entry
                WHERE copied_at >= ?2 AND instr(searched, ?3) > 0 ORDER BY id DESC LIMIT ?4",
            )?
            .query_map((LISTED_CHARS, now - LIFETIME_SECS, fold(input.trim()), limit), read_entry)?
            .collect()
    }

    /// `None` if it was removed.
    pub fn content(&self, id: i64) -> rusqlite::Result<Option<ClipboardContent>> {
        self.database
            .query_row(
                "SELECT text, image, thumbnail, width, height FROM entry WHERE id = ?1",
                [id],
                read_content,
            )
            .optional()
    }

    /// `None` for text, or if it was removed.
    pub fn thumbnail(&self, id: i64) -> rusqlite::Result<Option<Vec<u8>>> {
        let thumbnail = self.database.query_row("SELECT thumbnail FROM entry WHERE id = ?1", [id], |row| row.get(0));
        Ok(thumbnail.optional()?.flatten())
    }

    /// Notes that the entry was used again, which moves it to the top.
    pub fn record_use(&mut self, id: i64, now: i64) -> rusqlite::Result<()> {
        self.database.execute(
            "UPDATE entry SET id = (SELECT MAX(id) + 1 FROM entry), copied_at = ?2 WHERE id = ?1",
            [id, now],
        )?;
        Ok(())
    }

    pub fn remove(&mut self, id: i64) -> rusqlite::Result<()> {
        self.database.execute("DELETE FROM entry WHERE id = ?1", [id])?;
        Ok(())
    }

    pub fn clear(&mut self) -> rusqlite::Result<()> {
        self.database.execute_batch("DELETE FROM entry; VACUUM")
    }

    /// Deletes what is past its lifetime, and the oldest of too many images.
    pub fn remove_old(&mut self, now: i64) -> rusqlite::Result<()> {
        self.database.execute("DELETE FROM entry WHERE copied_at < ?1", [now - LIFETIME_SECS])?;
        self.database.execute(
            "DELETE FROM entry WHERE id IN
            (SELECT id FROM entry WHERE width IS NOT NULL ORDER BY id DESC LIMIT -1 OFFSET ?1)",
            [MAX_IMAGES],
        )?;
        Ok(())
    }
}

/// Images are found by the word "image".
fn searched_text(content: &ClipboardContent) -> String {
    match content {
        ClipboardContent::Text(text) => fold(&text.chars().take(SEARCHED_CHARS).collect::<String>()),
        ClipboardContent::Image(_) => "image".to_owned(),
    }
}

fn read_content(row: &Row) -> rusqlite::Result<ClipboardContent> {
    if let Some(text) = row.get(0)? {
        return Ok(ClipboardContent::Text(text));
    }
    Ok(ClipboardContent::Image(CopiedImage {
        png: row.get(1)?,
        thumbnail: row.get(2)?,
        width: row.get(3)?,
        height: row.get(4)?,
    }))
}

fn read_entry(row: &Row) -> rusqlite::Result<ClipboardEntry> {
    let summary = match row.get(5)? {
        Some(text) => ClipboardSummary::Text(text),
        None => ClipboardSummary::Image { width: row.get(3)?, height: row.get(4)? },
    };
    Ok(ClipboardEntry { id: row.get(0)?, copied_at: row.get(1)?, source: row.get(2)?, summary })
}

#[cfg(test)]
mod tests {
    use super::*;

    const DAY: i64 = 24 * 3600;

    fn text(text: &str) -> ClipboardContent {
        ClipboardContent::Text(text.to_owned())
    }

    fn image(byte: u8) -> ClipboardContent {
        ClipboardContent::Image(CopiedImage { png: vec![byte; 9], thumbnail: vec![byte], width: byte.into(), height: 2 })
    }

    fn found(history: &ClipboardHistory, input: &str, now: i64) -> Vec<String> {
        let label = |entry: ClipboardEntry| match entry.summary {
            ClipboardSummary::Text(text) => text,
            ClipboardSummary::Image { width, .. } => format!("image {width}"),
        };
        history.search(input, 1000, now).unwrap().into_iter().map(label).collect()
    }

    #[test]
    fn finds_the_newest_first() {
        let mut history = ClipboardHistory::temporary().unwrap();
        history.add(&text("Grüße aus München"), Some("Mail"), 1).unwrap();
        history.add(&text("100% 'quoted'"), None, 1).unwrap();
        history.add(&image(7), Some("Preview"), 2).unwrap();
        assert_eq!(found(&history, "", 2), ["image 7", "100% 'quoted'", "Grüße aus München"]);
        assert_eq!(found(&history, " MUNCHEN ", 2), ["Grüße aus München"]);
        assert_eq!(found(&history, "0% '", 2), ["100% 'quoted'"]);
        assert_eq!(found(&history, "%", 2), ["100% 'quoted'"]);
        assert_eq!(found(&history, "image", 2), ["image 7"]);
        let entries = history.search("", 1, 2).unwrap();
        assert_eq!((entries.len(), entries[0].source.as_deref(), entries[0].copied_at), (1, Some("Preview"), 2));
    }

    #[test]
    fn keeps_one_copy_of_the_same_content() {
        let mut history = ClipboardHistory::temporary().unwrap();
        for letter in ["a", "b", "a"] {
            history.add(&text(letter), None, 1).unwrap();
        }
        for byte in [1, 2, 1] {
            history.add(&image(byte), None, 1).unwrap();
        }
        assert_eq!(found(&history, "", 1), ["image 1", "image 2", "a", "b"]);
        let last = history.search("", 9, 1).unwrap()[3].id;
        history.record_use(last, 2).unwrap();
        assert_eq!(found(&history, "", 2), ["b", "image 1", "image 2", "a"]);
    }

    #[test]
    fn returns_the_whole_content() {
        let mut history = ClipboardHistory::temporary().unwrap();
        let long = "ä".repeat(20_000);
        history.add(&text(&long), None, 1).unwrap();
        history.add(&image(1), None, 1).unwrap();
        let entries = history.search("", 9, 1).unwrap();
        assert_eq!(entries[1].summary, ClipboardSummary::Text("ä".repeat(LISTED_CHARS as usize)));
        assert_eq!(history.thumbnail(entries[0].id).unwrap(), Some(vec![1]));
        assert_eq!(history.thumbnail(entries[1].id).unwrap(), None);
        assert_eq!(history.content(entries[1].id).unwrap(), Some(text(&long)));
        assert_eq!(history.content(entries[0].id).unwrap(), Some(image(1)));
        history.remove(entries[0].id).unwrap();
        assert_eq!(history.content(entries[0].id).unwrap(), None);
    }

    #[test]
    fn forgets_old_entries_and_surplus_images() {
        let mut history = ClipboardHistory::temporary().unwrap();
        history.add(&text("old"), None, 0).unwrap();
        history.add(&text("recent"), None, 20 * DAY).unwrap();
        assert_eq!(found(&history, "", 31 * DAY), ["recent"]);
        for byte in 0..=MAX_IMAGES as u8 {
            history.add(&image(byte), None, 31 * DAY).unwrap();
        }
        let left = found(&history, "", 31 * DAY);
        assert_eq!(left.len(), MAX_IMAGES as usize + 1);
        assert!(!left.contains(&"image 0".to_owned()) && left.contains(&"recent".to_owned()));
        assert_eq!(found(&history, "", 0).len(), left.len());
    }

    #[test]
    fn clearing_leaves_nothing_on_disk() {
        let path = std::env::temp_dir().join(format!("sift-clipboard-{}.db", std::process::id()));
        let _ = std::fs::remove_file(&path);
        let holds_secret = || std::fs::read(&path).unwrap().windows(9).any(|bytes| bytes == b"my-secret");
        ClipboardHistory::open(&path).unwrap().add(&text("my-secret"), None, 1).unwrap();
        let mut history = ClipboardHistory::open(&path).unwrap();
        assert_eq!(found(&history, "", 1), ["my-secret"]);
        assert!(holds_secret());
        history.clear().unwrap();
        assert!(!holds_secret() && found(&history, "", 1).is_empty());
        drop(history);
        std::fs::remove_file(path).unwrap();
    }
}
