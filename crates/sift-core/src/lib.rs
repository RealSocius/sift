//! Sift's search core. Knows nothing about macOS: callers supply the
//! candidates and carry out whatever the user picks.

pub mod calculator;
mod engine;
mod index;
mod matching;
mod usage;

pub use engine::{Engine, Item, SearchResult, SettingsPage};
pub use index::{FileIndex, IndexRules};
pub use rusqlite::Error as HistoryError;
