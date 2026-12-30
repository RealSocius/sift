//! Finds out which Git repository a file belongs to, without running Git.

use std::{fs, path::Path};

use crate::matching::fold;

/// A folder with the files of a repository: the main one or a worktree.
#[derive(Clone, Debug, PartialEq)]
pub struct Checkout {
    pub repository: String,
    /// `None` for the main one. Leaves out a `repository` it starts with.
    pub worktree: Option<String>,
    /// Full path of the folder.
    pub root: String,
}

impl Checkout {
    /// The one that `path` is in, or the root of. Reads the disk.
    pub fn containing(path: &Path) -> Option<Self> {
        path.ancestors().find_map(Self::at)
    }

    /// The one with this root, if it is one.
    pub fn at(root: &Path) -> Option<Self> {
        let git = root.join(".git");
        let kind = fs::metadata(&git).ok()?;
        let folder = name(root)?;
        // Worktrees and submodules have a file that says where the folder is.
        let main = if kind.is_file() { main_repository(root, &fs::read_to_string(git).ok()?) } else { None };
        let root = root.to_str()?.to_owned();
        Some(match main {
            Some(repository) => Self { worktree: Some(shorten(&folder, &repository)), repository, root },
            None => Self { repository: folder, worktree: None, root },
        })
    }

    pub(crate) fn is_worktree(&self) -> bool {
        self.worktree.is_some()
    }

    /// What the user may type to find it, prepared for matching.
    pub(crate) fn names(&self) -> String {
        match &self.worktree {
            Some(worktree) => fold(&format!("{}-{worktree}", self.repository)),
            None => fold(&self.repository),
        }
    }
}

/// The repository that a worktree belongs to, or `None` for a submodule.
fn main_repository(root: &Path, git_file: &str) -> Option<String> {
    let own = root.join(git_file.strip_prefix("gitdir:")?.trim());
    let shared = fs::canonicalize(own.join(fs::read_to_string(own.join("commondir")).ok()?.trim())).ok()?;
    let shared_name = name(&shared)?;
    // Without files of its own, a repository is often a folder such as `sift.git`.
    if shared_name.starts_with('.') { name(shared.parent()?) } else { Some(shared_name.trim_end_matches(".git").to_owned()) }
}

fn shorten(worktree: &str, repository: &str) -> String {
    let rest = worktree.strip_prefix(repository).and_then(|rest| rest.strip_prefix(['-', '_', '.']));
    rest.filter(|rest| !rest.is_empty()).unwrap_or(worktree).to_owned()
}

fn name(path: &Path) -> Option<String> {
    Some(path.file_name()?.to_str()?.to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::index::tests::Disk;

    #[test]
    fn finds_repository_and_worktree() {
        let disk = Disk::new("git", &["app/.git/worktrees/one/x", "app/src/main.rs", "app/lib/.git", "app-one/src/main.rs", "two/x", "none/x"]);
        let write = |path: &str, text: &str| fs::write(disk.path(path), text).unwrap();
        write("app/lib/.git", "gitdir: ../.git/modules/lib\n");
        write("app/.git/worktrees/one/commondir", "../..\n");
        write("app-one/.git", &format!("gitdir: {}\n", disk.path("app/.git/worktrees/one")));
        write("two/.git", "gitdir: ../app/.git/worktrees/one\n");
        let found = |path: &str| {
            let checkout = Checkout::containing(Path::new(&disk.path(path)))?;
            Some((checkout.repository, checkout.worktree.unwrap_or_default(), checkout.root))
        };
        let expected = |repository: &str, worktree: &str, root: &str| Some((repository.into(), worktree.into(), disk.path(root)));
        assert_eq!(found("app/src/main.rs"), expected("app", "", "app"));
        assert_eq!(found("app"), expected("app", "", "app"));
        assert_eq!(found("app/lib/x"), expected("lib", "", "app/lib"));
        assert_eq!(found("app-one/src/main.rs"), expected("app", "one", "app-one"));
        assert_eq!(found("two/x"), expected("app", "two", "two"));
        assert_eq!(found("none/x"), None);
    }
}
