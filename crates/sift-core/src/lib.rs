//! Sift's search core. Knows nothing about macOS: callers supply the
//! candidates and carry out whatever the user picks.

pub mod calculator;
mod clipboard;
mod engine;
mod index;
mod matching;
mod paths;
mod usage;

pub use clipboard::{ClipboardContent, ClipboardEntry, ClipboardHistory, ClipboardSummary, CopiedImage};
pub use engine::{Engine, Item, SearchResult, SettingsPage};
pub use index::{FileIndex, IndexRules};
pub use paths::list_path;
pub use rusqlite::Error as HistoryError;
