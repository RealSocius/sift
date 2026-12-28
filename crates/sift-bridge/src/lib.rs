//! The Swift-facing API. Only translates types; logic belongs in sift-core.

use std::{
    path::Path,
    sync::{Arc, Mutex, MutexGuard, PoisonError},
    time::{SystemTime, UNIX_EPOCH},
};

uniffi::setup_scaffolding!();

/// An app, a folder or a file.
#[derive(uniffi::Record)]
pub struct Item {
    pub name: String,
    pub path: String,
    pub is_folder: bool,
}

/// A page of System Settings. `other_names` are its names in other languages.
#[derive(uniffi::Record)]
pub struct SettingsPage {
    pub name: String,
    pub other_names: Vec<String>,
    pub path: String,
}

#[derive(uniffi::Enum)]
pub enum SearchResult {
    Calculation { value: String },
    App { name: String, path: String },
    Setting { name: String, path: String },
    Folder { name: String, path: String },
    File { name: String, path: String },
}

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum SiftError {
    #[error("usage history: {reason}")]
    History { reason: String },
}

impl From<sift_core::HistoryError> for SiftError {
    fn from(error: sift_core::HistoryError) -> Self {
        Self::History { reason: error.to_string() }
    }
}

/// What a file index leaves out; see `sift_core::IndexRules`.
#[derive(uniffi::Record)]
pub struct IndexRules {
    pub generated: Vec<String>,
    pub generated_in_projects: Vec<String>,
    pub project_files: Vec<String>,
    pub packages: Vec<String>,
    pub skipped_extensions: Vec<String>,
    pub skipped_paths: Vec<String>,
}

#[derive(uniffi::Object)]
pub struct FileIndex {
    index: sift_core::FileIndex,
}

#[uniffi::export]
impl FileIndex {
    /// Empty until `scan`.
    #[uniffi::constructor]
    pub fn new(roots: Vec<String>, rules: IndexRules) -> Self {
        let rules = sift_core::IndexRules {
            generated: rules.generated.into_iter().collect(),
            generated_in_projects: rules.generated_in_projects.into_iter().collect(),
            project_files: rules.project_files.into_iter().collect(),
            packages: rules.packages.into_iter().collect(),
            skipped_extensions: rules.skipped_extensions.into_iter().collect(),
            skipped_paths: rules.skipped_paths.into_iter().collect(),
        };
        Self { index: sift_core::FileIndex::new(roots, rules) }
    }

    /// Reads all names from the disk, which takes seconds.
    pub fn scan(&self) {
        self.index.scan();
    }

    /// Reads changed folders again; with `is_deep`, also all below them.
    pub fn update(&self, paths: Vec<String>, is_deep: bool) {
        self.index.update(&paths, is_deep);
    }

    /// How many files and folders it holds.
    pub fn count(&self) -> u64 {
        self.index.len() as u64
    }

    /// Folders that macOS didn't allow reading.
    pub fn unreadable(&self) -> Vec<String> {
        self.index.unreadable()
    }
}

#[derive(uniffi::Object)]
pub struct SiftEngine {
    engine: Mutex<sift_core::Engine>,
}

#[uniffi::export]
impl SiftEngine {
    /// Usage history lasts only as long as this object.
    #[uniffi::constructor]
    #[allow(clippy::new_without_default)]
    pub fn new() -> Self {
        Self { engine: Mutex::default() }
    }

    /// Keeps usage history in a database at `path`, created if missing.
    #[uniffi::constructor]
    pub fn with_history(path: String) -> Result<Self, SiftError> {
        let engine = sift_core::Engine::with_history(Path::new(&path))?;
        Ok(Self { engine: Mutex::new(engine) })
    }

    /// Replaces the set of apps to search.
    pub fn set_apps(&self, apps: Vec<Item>) {
        self.lock().set_apps(into_core(apps));
    }

    /// Replaces the set of settings pages to search.
    pub fn set_settings(&self, pages: Vec<SettingsPage>) {
        let pages = pages.into_iter().map(|SettingsPage { name, other_names, path }| {
            sift_core::SettingsPage { name, other_names, path }
        });
        self.lock().set_settings(pages.collect());
    }

    /// Notes that the user opened what is at `path` after typing `query`.
    pub fn record_use(&self, path: String, query: String) -> Result<(), SiftError> {
        Ok(self.lock().record_use(&path, &query, now())?)
    }

    /// Forgets everything the user opened.
    pub fn clear_history(&self) -> Result<(), SiftError> {
        Ok(self.lock().clear_history()?)
    }

    pub fn search(&self, query: String, files: Vec<Item>, limit: u32) -> Vec<SearchResult> {
        from_core(self.lock().search(&query, &into_core(files), limit as usize, now()))
    }

    /// Like `search`, with the files from `index` and any others in `files`.
    pub fn search_index(
        &self, query: String, index: Arc<FileIndex>, files: Vec<Item>, limit: u32,
    ) -> Vec<SearchResult> {
        from_core(self.lock().search_index(&query, &index.index, &into_core(files), limit as usize, now()))
    }
}

impl SiftEngine {
    fn lock(&self) -> MutexGuard<'_, sift_core::Engine> {
        self.engine.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// What is on the disk at a path that is still being typed; see
/// `sift_core::list_path`.
#[uniffi::export]
pub fn list_path(path: String, limit: u32) -> Vec<SearchResult> {
    from_core(sift_core::list_path(&path, limit as usize))
}

fn from_core(results: Vec<sift_core::SearchResult>) -> Vec<SearchResult> {
    results
        .into_iter()
        .map(|result| match result {
            sift_core::SearchResult::Calculation { value } => SearchResult::Calculation { value },
            sift_core::SearchResult::App { app } => SearchResult::App { name: app.name, path: app.path },
            sift_core::SearchResult::Setting { page } => SearchResult::Setting { name: page.name, path: page.path },
            sift_core::SearchResult::Folder { folder } => SearchResult::Folder { name: folder.name, path: folder.path },
            sift_core::SearchResult::File { file } => SearchResult::File { name: file.name, path: file.path },
        })
        .collect()
}

fn into_core(items: Vec<Item>) -> Vec<sift_core::Item> {
    items
        .into_iter()
        .map(|Item { name, path, is_folder }| sift_core::Item { name, path, is_folder })
        .collect()
}

fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |elapsed| elapsed.as_secs() as i64)
}
