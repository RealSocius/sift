//! Sift's search core. Knows nothing about macOS: callers supply the
//! candidates and carry out whatever the user picks.

pub mod calculator;
mod clipboard;
mod engine;
mod favorites;
mod git;
mod index;
mod matching;
mod paths;
mod usage;

pub use clipboard::{ClipboardContent, ClipboardEntry, ClipboardHistory, ClipboardSummary, CopiedImage};
pub use engine::{Command, Engine, Item, SearchResult, SettingsPage, Start};
pub use git::Checkout;
pub use index::{FileIndex, IndexRules};
pub use paths::list_path;
pub use rusqlite::Error as HistoryError;
