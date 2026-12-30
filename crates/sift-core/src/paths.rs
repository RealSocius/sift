//! Lists what is on the disk at a path that is still being typed.

use std::{fs, path::Path};

use crate::{
    engine::{Item, SearchResult},
    git::Checkout,
    matching::fold,
};

/// What is in the folder before the last slash of `path` and starts with the
/// text after it: a full match, then folders, then files. Hidden files only
/// count if that text starts with a dot. Reads the disk, which can take long.
pub fn list_path(path: &str, limit: usize) -> Vec<SearchResult> {
    let Some(name_start) = path.rfind('/').map(|slash| slash + 1) else { return Vec::new() };
    let (folder, typed) = path.split_at(name_start);
    let Ok(entries) = fs::read_dir(folder) else { return Vec::new() };
    let wants_hidden = typed.starts_with('.');
    let typed = fold(typed);
    let mut found: Vec<Item> = entries
        .flatten()
        .filter_map(|entry| {
            let name = entry.file_name().into_string().ok()?;
            if name.starts_with('.') != wants_hidden || !fold(&name).starts_with(&typed) {
                return None;
            }
            let kind = entry.file_type().ok()?;
            let is_folder = kind.is_dir() || (kind.is_symlink() && entry.path().is_dir());
            Some(Item { path: format!("{folder}{name}"), name, is_folder, checkout: None })
        })
        .collect();
    found.sort_by_cached_key(|item| {
        let name = fold(&item.name);
        (name != typed, !item.is_folder, name)
    });
    found
        .into_iter()
        .take(limit)
        .map(|item| Item { checkout: Checkout::containing(Path::new(&item.path)), ..item })
        .map(|item| match item.is_folder {
            true => SearchResult::Folder { folder: item },
            false => SearchResult::File { file: item },
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::index::tests::Disk;

    /// Names in the order shown, folders with a slash at the end.
    fn listed(path: &str, limit: usize) -> Vec<String> {
        list_path(path, limit)
            .into_iter()
            .map(|result| match result {
                SearchResult::Folder { folder } => folder.name + "/",
                SearchResult::File { file } => file.name,
                other => panic!("{other:?}"),
            })
            .collect()
    }

    #[test]
    fn lists_folders_before_files() {
        let disk = Disk::new("paths", &["b.txt", "a.txt", "Src/deep.txt", "docs/", ".git/", ".env"]);
        assert_eq!(listed(&disk.path(""), 9), ["docs/", "Src/", "a.txt", "b.txt"]);
        assert_eq!(listed(&disk.path("."), 9), [".git/", ".env"]);
        assert_eq!(listed(&disk.path("Src/"), 9), ["deep.txt"]);
        assert_eq!(listed(&disk.path(""), 2), ["docs/", "Src/"]);
        assert_eq!(list_path(&disk.path("Src/d"), 9)[0].path(), Some(&*disk.path("Src/deep.txt")));
        assert!(listed(&disk.path("nowhere/"), 9).is_empty());
    }

    #[test]
    fn matches_the_start_of_names() {
        let disk = Disk::new("path-names", &["Mu\u{308}ll/", "read/", "readme-1/", "readme-2/", "README"]);
        assert_eq!(listed(&disk.path("mül"), 9).len(), 1);
        assert!(listed(&disk.path("ead"), 9).is_empty());
        // Typed in full, a name leads even when others would fill the list.
        assert_eq!(listed(&disk.path("readme"), 2), ["README", "readme-1/"]);
    }

    #[test]
    fn follows_links_to_folders() {
        let disk = Disk::new("path-links", &["real/file.txt"]);
        std::os::unix::fs::symlink(disk.path("real"), disk.path("link")).unwrap();
        assert_eq!(listed(&disk.path("li"), 9), ["link/"]);
        assert_eq!(listed(&disk.path("link/"), 9), ["file.txt"]);
    }

    #[test]
    fn lists_the_root() {
        assert!(list_path("/us", 9).iter().any(|result| result.path() == Some("/usr")));
    }
}
