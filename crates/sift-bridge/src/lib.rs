//! The Swift-facing API. Only translates types; logic belongs in sift-core.

use std::sync::{PoisonError, RwLock};

uniffi::setup_scaffolding!();

#[derive(uniffi::Record)]
pub struct AppEntry {
    pub name: String,
    pub path: String,
}

#[derive(uniffi::Enum)]
pub enum SearchResult {
    Calculation { value: String },
    App { name: String, path: String },
}

#[derive(uniffi::Object)]
pub struct SiftEngine {
    engine: RwLock<sift_core::Engine>,
}

#[uniffi::export]
impl SiftEngine {
    #[uniffi::constructor]
    #[allow(clippy::new_without_default)]
    pub fn new() -> Self {
        Self { engine: RwLock::default() }
    }

    /// Replaces the set of apps to search.
    pub fn set_apps(&self, apps: Vec<AppEntry>) {
        let apps = apps
            .into_iter()
            .map(|AppEntry { name, path }| sift_core::App { name, path })
            .collect();
        self.engine
            .write()
            .unwrap_or_else(PoisonError::into_inner)
            .set_apps(apps);
    }

    pub fn search(&self, query: String, limit: u32) -> Vec<SearchResult> {
        self.engine
            .read()
            .unwrap_or_else(PoisonError::into_inner)
            .search(&query, limit as usize)
            .into_iter()
            .map(|result| match result {
                sift_core::SearchResult::Calculation { value } => SearchResult::Calculation { value },
                sift_core::SearchResult::App { app } => SearchResult::App {
                    name: app.name,
                    path: app.path,
                },
            })
            .collect()
    }
}
