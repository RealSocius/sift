//! Sift's search core. Knows nothing about macOS: callers supply the
//! candidates and carry out whatever the user picks.

pub mod calculator;
mod engine;
mod matching;

pub use engine::{App, Engine, SearchResult};
