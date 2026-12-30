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
    pub checkout: Option<Checkout>,
}

/// Where a file belongs in Git; see `sift_core::Checkout`.
#[derive(uniffi::Record)]
pub struct Checkout {
    pub repository: String,
    pub worktree: Option<String>,
    pub root: String,
}

impl From<sift_core::Checkout> for Checkout {
    fn from(sift_core::Checkout { repository, worktree, root }: sift_core::Checkout) -> Self {
        Self { repository, worktree, root }
    }
}

impl From<Checkout> for sift_core::Checkout {
    fn from(Checkout { repository, worktree, root }: Checkout) -> Self {
        Self { repository, worktree, root }
    }
}

/// A page of System Settings. `other_names` are its names in other languages.
#[derive(uniffi::Record)]
pub struct SettingsPage {
    pub name: String,
    pub other_names: Vec<String>,
    pub path: String,
}

/// Something Sift itself or a plugin can do.
#[derive(uniffi::Record)]
pub struct Command {
    pub name: String,
    pub other_names: Vec<String>,
    pub id: String,
}

#[derive(uniffi::Enum)]
pub enum SearchResult {
    Calculation { value: String },
    App { name: String, path: String },
    Command { name: String, id: String },
    Setting { name: String, path: String },
    Folder { name: String, path: String, checkout: Option<Checkout> },
    File { name: String, path: String, checkout: Option<Checkout> },
    /// Look for what was typed on the web.
    WebSearch,
}

/// What to show before the user types.
#[derive(uniffi::Record)]
pub struct Start {
    pub favorites: Vec<SearchResult>,
    pub recent: Vec<SearchResult>,
}

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum SiftError {
    #[error("history: {reason}")]
    History { reason: String },
    #[error("index: {reason}")]
    Index { reason: String },
}

impl From<sift_core::HistoryError> for SiftError {
    fn from(error: sift_core::HistoryError) -> Self {
        Self::History { reason: error.to_string() }
    }
}

impl From<std::io::Error> for SiftError {
    fn from(error: std::io::Error) -> Self {
        Self::Index { reason: error.to_string() }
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

    /// Fills the index from a file made by `save`, which takes a moment. What
    /// changed since then is missing until `scan`.
    pub fn load(&self, path: String) -> Result<(), SiftError> {
        Ok(self.index.load(Path::new(&path))?)
    }

    pub fn save(&self, path: String) -> Result<(), SiftError> {
        Ok(self.index.save(Path::new(&path))?)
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
    /// Usage history and favorites last only as long as this object.
    #[uniffi::constructor]
    #[allow(clippy::new_without_default)]
    pub fn new() -> Self {
        Self { engine: Mutex::default() }
    }

    /// Keeps usage history and favorites in a database at `path`, created if missing.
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

    /// Replaces the set of commands to search.
    pub fn set_commands(&self, commands: Vec<Command>) {
        let commands = commands
            .into_iter()
            .map(|Command { name, other_names, id }| sift_core::Command { name, other_names, id });
        self.lock().set_commands(commands.collect());
    }

    /// Replaces the extensions of folders that count as files, such as `numbers`.
    pub fn set_packages(&self, extensions: Vec<String>) {
        self.lock().set_packages(extensions.into_iter().collect());
    }

    /// Whether `search` also offers to look on the web.
    pub fn set_offers_web_search(&self, offers: bool) {
        self.lock().set_offers_web_search(offers);
    }

    /// Paths, or the ids of commands, in the order they were added.
    pub fn favorites(&self) -> Vec<String> {
        self.lock().favorites().to_vec()
    }

    /// Adds a path or the id of a command, or removes it if it is a favorite
    /// already. If there is no room, it takes the place of one that no longer
    /// exists. Returns false if all still do.
    pub fn toggle_favorite(&self, id: String) -> Result<bool, SiftError> {
        Ok(self.lock().toggle_favorite(&id)?)
    }

    /// Favorites, then the last few things the user opened, at most `limit` in all.
    pub fn start(&self, limit: u32) -> Start {
        let start = self.lock().start(limit as usize);
        Start { favorites: from_core(start.favorites), recent: from_core(start.recent) }
    }

    /// Notes that the user opened what has this path or id after typing `query`.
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

    /// Files that `search` may show for `query`. Slow enough to block typing, so
    /// call it in the background.
    pub fn file_candidates(&self, query: String, index: Arc<FileIndex>) -> Vec<Item> {
        // Its own line, so that the engine is free again while the index is searched.
        let opened = self.lock().opened();
        let found = index.index.candidates(&query, &opened).into_iter();
        found
            .map(|sift_core::Item { name, path, is_folder, checkout }| {
                Item { name, path, is_folder, checkout: checkout.map(Checkout::from) }
            })
            .collect()
    }
}

impl SiftEngine {
    fn lock(&self) -> MutexGuard<'_, sift_core::Engine> {
        self.engine.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

#[derive(uniffi::Record)]
pub struct CopiedImage {
    pub png: Vec<u8>,
    pub thumbnail: Vec<u8>,
    pub width: u32,
    pub height: u32,
}

#[derive(uniffi::Enum)]
pub enum ClipboardContent {
    Text { text: String },
    Image { image: CopiedImage },
}

#[derive(uniffi::Enum)]
pub enum ClipboardSummary {
    /// Only the start.
    Text { start: String },
    Image { width: u32, height: u32 },
}

/// `copied_at` is in Unix seconds.
#[derive(uniffi::Record)]
pub struct ClipboardEntry {
    pub id: i64,
    pub summary: ClipboardSummary,
    pub source: Option<String>,
    pub copied_at: i64,
}

#[derive(uniffi::Object)]
pub struct ClipboardHistory {
    history: Mutex<sift_core::ClipboardHistory>,
}

#[uniffi::export]
impl ClipboardHistory {
    /// Keeps the history in a database at `path`, created if missing.
    #[uniffi::constructor]
    pub fn with_file(path: String) -> Result<Self, SiftError> {
        let history = sift_core::ClipboardHistory::open(Path::new(&path))?;
        Ok(Self { history: Mutex::new(history) })
    }

    /// Lasts only as long as this object.
    #[uniffi::constructor]
    pub fn temporary() -> Result<Self, SiftError> {
        Ok(Self { history: Mutex::new(sift_core::ClipboardHistory::temporary()?) })
    }

    /// `source` is the name of the app it was copied in.
    pub fn add(&self, content: ClipboardContent, source: Option<String>) -> Result<(), SiftError> {
        Ok(self.lock().add(&content.into(), source.as_deref(), now())?)
    }

    /// Newest first; everything for an empty `query`.
    pub fn search(&self, query: String, limit: u32) -> Result<Vec<ClipboardEntry>, SiftError> {
        let entries = self.lock().search(&query, limit, now())?;
        Ok(entries.into_iter().map(ClipboardEntry::from).collect())
    }

    /// Nil if it was removed.
    pub fn content(&self, id: i64) -> Result<Option<ClipboardContent>, SiftError> {
        Ok(self.lock().content(id)?.map(ClipboardContent::from))
    }

    /// Nil for text, or if it was removed.
    pub fn thumbnail(&self, id: i64) -> Result<Option<Vec<u8>>, SiftError> {
        Ok(self.lock().thumbnail(id)?)
    }

    /// Moves the entry to the top.
    pub fn record_use(&self, id: i64) -> Result<(), SiftError> {
        Ok(self.lock().record_use(id, now())?)
    }

    pub fn remove(&self, id: i64) -> Result<(), SiftError> {
        Ok(self.lock().remove(id)?)
    }

    pub fn clear(&self) -> Result<(), SiftError> {
        Ok(self.lock().clear()?)
    }

    /// Deletes what is too old to keep. Adding does this too.
    pub fn remove_old(&self) -> Result<(), SiftError> {
        Ok(self.lock().remove_old(now())?)
    }
}

impl ClipboardHistory {
    fn lock(&self) -> MutexGuard<'_, sift_core::ClipboardHistory> {
        self.history.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

impl From<ClipboardContent> for sift_core::ClipboardContent {
    fn from(content: ClipboardContent) -> Self {
        match content {
            ClipboardContent::Text { text } => Self::Text(text),
            ClipboardContent::Image { image: CopiedImage { png, thumbnail, width, height } } => {
                Self::Image(sift_core::CopiedImage { png, thumbnail, width, height })
            }
        }
    }
}

impl From<sift_core::ClipboardContent> for ClipboardContent {
    fn from(content: sift_core::ClipboardContent) -> Self {
        match content {
            sift_core::ClipboardContent::Text(text) => Self::Text { text },
            sift_core::ClipboardContent::Image(sift_core::CopiedImage { png, thumbnail, width, height }) => {
                Self::Image { image: CopiedImage { png, thumbnail, width, height } }
            }
        }
    }
}

impl From<sift_core::ClipboardEntry> for ClipboardEntry {
    fn from(entry: sift_core::ClipboardEntry) -> Self {
        let summary = match entry.summary {
            sift_core::ClipboardSummary::Text(start) => ClipboardSummary::Text { start },
            sift_core::ClipboardSummary::Image { width, height } => ClipboardSummary::Image { width, height },
        };
        Self { id: entry.id, summary, source: entry.source, copied_at: entry.copied_at }
    }
}

/// Where the file or folder at `path` belongs in Git. Reads the disk.
#[uniffi::export]
pub fn find_checkout(path: String) -> Option<Checkout> {
    sift_core::Checkout::containing(Path::new(&path)).map(Checkout::from)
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
            sift_core::SearchResult::Command { command } => {
                SearchResult::Command { name: command.name, id: command.id }
            }
            sift_core::SearchResult::Setting { page } => SearchResult::Setting { name: page.name, path: page.path },
            sift_core::SearchResult::Folder { folder: sift_core::Item { name, path, checkout, .. } } => {
                SearchResult::Folder { name, path, checkout: checkout.map(Checkout::from) }
            }
            sift_core::SearchResult::File { file: sift_core::Item { name, path, checkout, .. } } => {
                SearchResult::File { name, path, checkout: checkout.map(Checkout::from) }
            }
            sift_core::SearchResult::WebSearch => SearchResult::WebSearch,
        })
        .collect()
}

fn into_core(items: Vec<Item>) -> Vec<sift_core::Item> {
    items
        .into_iter()
        .map(|Item { name, path, is_folder, checkout }| {
            sift_core::Item { name, path, is_folder, checkout: checkout.map(sift_core::Checkout::from) }
        })
        .collect()
}

fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |elapsed| elapsed.as_secs() as i64)
}
