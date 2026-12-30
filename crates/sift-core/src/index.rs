//! An index of file and folder names, searched in memory.
//!
//! Folders form a tree. Each holds the names of its files in one string, so a
//! search runs over a few megabytes of text without following pointers to
//! every file.

mod storage;

use std::{
    cmp::Ordering,
    collections::{BTreeSet, HashMap, HashSet},
    fs, io,
    path::Path,
    sync::{PoisonError, RwLock},
    thread,
};

use memchr::{memchr, memmem, memrchr};

use crate::{
    engine::Item,
    git::Checkout,
    matching::{FileQuery, fold},
};

/// Can't occur in a file name.
const SEPARATOR: char = '/';

/// Copies of one name worth returning: as many as a results list shows.
const MAX_SAME_NAME: usize = 9;

/// How many matches to keep while searching. Short queries match most names,
/// and only the best few are ever shown.
const MAX_KEPT: usize = 2000;

/// What to leave out. Hidden files always are.
#[derive(Clone, Debug, Default)]
pub struct IndexRules {
    /// Names of folders to leave out everywhere.
    pub generated: HashSet<String>,
    /// Names of folders to leave out next to one of `project_files`.
    pub generated_in_projects: HashSet<String>,
    pub project_files: HashSet<String>,
    /// Extensions of folders that count as files, such as documents.
    pub packages: HashSet<String>,
    /// Extensions of folders to leave out.
    pub skipped_extensions: HashSet<String>,
    /// Full paths of folders to leave out.
    pub skipped_paths: HashSet<String>,
}

/// Finds files below a few root folders by name. Searching never waits for
/// the disk: changes are read first and then swapped in.
pub struct FileIndex {
    rules: IndexRules,
    roots: RwLock<Vec<Root>>,
}

struct Root {
    path: String,
    folder: Folder,
}

struct Folder {
    name: Box<str>,
    /// `name` prepared for matching.
    folded: Box<str>,
    files: Names,
    folders: Vec<Folder>,
    /// Can be found itself, but what it contains is left out.
    is_closed: bool,
    is_unreadable: bool,
    /// If this is its root.
    checkout: Option<Box<Checkout>>,
}

/// File names joined by `SEPARATOR`.
#[derive(Default, PartialEq)]
struct Names {
    original: Box<str>,
    /// The names prepared for matching, or `None` if they are the same.
    folded: Option<Box<str>>,
}

/// What a folder directly contains, after applying the rules.
struct Listing {
    files: Names,
    /// With whether each is closed.
    folders: Vec<(String, bool)>,
    checkout: Option<Box<Checkout>>,
}

struct Match<'a> {
    score: f64,
    folded: &'a str,
    /// Position among the names of the folder, or `None` for the folder itself.
    file: Option<usize>,
    /// Index into the list of visited folders.
    folder: usize,
    is_in_worktree: bool,
}

/// Matches from a part of the index.
#[derive(Default)]
struct Found<'a> {
    folders: Vec<Match<'a>>,
    files: Vec<Match<'a>>,
}

struct Visited<'a> {
    folder: &'a Folder,
    parent: Option<usize>,
    root: &'a str,
    /// The closest one around the folder.
    checkout: Option<&'a Checkout>,
}

impl FileIndex {
    /// Empty until `scan`.
    pub fn new(roots: Vec<String>, rules: IndexRules) -> Self {
        let roots = roots.into_iter().map(|path| Root { path, folder: Folder::empty("") }).collect();
        Self { rules, roots: RwLock::new(roots) }
    }

    /// Reads everything from the disk.
    pub fn scan(&self) {
        let paths: Vec<String> = self.read().iter().map(|root| root.path.clone()).collect();
        for (i, path) in paths.iter().enumerate() {
            let folder = Folder::scan(path, "", &self.rules);
            let old = std::mem::replace(&mut self.write()[i].folder, folder);
            drop(old);  // Outside the lock, because it takes a while.
        }
    }

    /// Fills the index from a file made by `save`. What changed since then is
    /// missing until `scan`.
    pub fn load(&self, path: &Path) -> io::Result<()> {
        let folders = storage::load(&self.read(), &self.rules, path)?;
        for (root, folder) in self.write().iter_mut().zip(folders) {
            root.folder = folder;
        }
        Ok(())
    }

    pub fn save(&self, path: &Path) -> io::Result<()> {
        storage::save(&self.read(), &self.rules, path)
    }

    /// Reads folders again in which something changed. With `is_deep`, also
    /// everything below them.
    pub fn update(&self, paths: &[String], is_deep: bool) {
        let mut scanned: Vec<&str> = Vec::new();
        for path in paths.iter().map(|path| path.trim_end_matches(SEPARATOR)).collect::<BTreeSet<_>>() {
            if scanned.iter().any(|folder| below(path, folder).is_some()) {
                continue;
            }
            let known: Option<HashSet<(String, bool)>> = self.with_folder(path, |folder, _| {
                (!folder.is_closed).then(|| folder.folders.iter().map(Folder::key).collect())
            }).flatten();
            // Unknown folders are left out, or new: then their parent changed too.
            let Some(known) = known else { continue };
            if is_deep {
                scanned.push(path);
                let name = path.rsplit(SEPARATOR).next().unwrap_or_default();
                let scanned = Folder::scan(path, name, &self.rules);
                self.change_folder(path, |folder| {
                    let Folder { files, folders, is_unreadable, checkout, .. } = scanned;
                    folder.files = files;
                    folder.folders = folders;
                    folder.is_unreadable = is_unreadable;
                    folder.checkout = checkout;
                });
                continue;
            }
            // If it is gone, its parent changed too.
            let Ok(Listing { files, folders, checkout }) = list(path, &self.rules) else { continue };
            let new: Vec<Folder> = folders
                .iter()
                .filter(|key| !known.contains(*key))
                .map(|key| Folder::scan_child(path, key, &self.rules))
                .collect();
            let listed: HashSet<(String, bool)> = folders.into_iter().collect();
            self.change_folder(path, |folder| {
                folder.files = files;
                folder.folders.retain(|child| listed.contains(&child.key()));
                folder.folders.extend(new);
                folder.is_unreadable = false;
                folder.checkout = checkout;
            });
        }
    }

    /// The best matches for `input`, best first, and those of `opened` that are
    /// in the index: they may match too weakly to be among the best, but usage
    /// can lift them.
    pub fn candidates(&self, input: &str, opened: &[String]) -> Vec<Item> {
        /// Leaves room for usage to reorder them.
        const LIMIT: usize = 60;
        let mut found = self.search(input, LIMIT);
        let mut seen: HashSet<String> = found.iter().map(|item| item.path.clone()).collect();
        found.extend(opened.iter().filter_map(|path| self.get(path)).filter(|item| seen.insert(item.path.clone())));
        found
    }

    /// The best matches for `input`: up to `limit` folders and as many files.
    /// Guesses only if no name contains what was typed.
    fn search(&self, input: &str, limit: usize) -> Vec<Item> {
        let query = fold(input.trim());
        if query.chars().count() < 2 || query.contains(SEPARATOR) {
            return Vec::new();
        }
        let roots = self.read();
        let visited = visit(&roots);
        let mut found = in_parallel(&visited, |part, first| literal_matches(&query, part, first));
        if found.is_empty() {
            found = in_parallel(&visited, |part, first| guesses(&query, part, first));
        }
        [found.folders, found.files]
            .into_iter()
            .flat_map(|matches| best(matches, limit))
            .map(|found| {
                let mut path = path_of(&visited, found.folder);
                let checkout = visited[found.folder].checkout.cloned();
                let name = match found.file {
                    Some(file) => {
                        let name = visited[found.folder].folder.files.get(file);
                        path.push(SEPARATOR);
                        path.push_str(name);
                        name
                    }
                    None => &visited[found.folder].folder.name,
                };
                Item { name: name.to_owned(), path, is_folder: found.file.is_none(), checkout }
            })
            .collect()
    }

    /// The file or folder at `path`, if it is in the index.
    pub fn get(&self, path: &str) -> Option<Item> {
        let (parent, name) = path.rsplit_once(SEPARATOR)?;
        let (is_folder, checkout) = self.with_folder(parent, |folder, checkout| {
            if let Some(child) = folder.folders.iter().find(|child| &*child.name == name) {
                return Some((true, child.checkout.as_deref().or(checkout).cloned()));
            }
            let is_file = folder.files.original.split(SEPARATOR).any(|file| file == name);
            is_file.then(|| (false, checkout.cloned()))
        })??;
        Some(Item { name: name.to_owned(), path: path.to_owned(), is_folder, checkout })
    }

    /// How many files and folders the index holds.
    pub fn len(&self) -> usize {
        self.read().iter().map(|root| root.folder.len()).sum()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }

    /// Folders that the system didn't allow reading.
    pub fn unreadable(&self) -> Vec<String> {
        let mut found = Vec::new();
        for root in self.read().iter() {
            root.folder.add_unreadable(&root.path, &mut found);
        }
        found
    }

    fn read(&self) -> std::sync::RwLockReadGuard<'_, Vec<Root>> {
        self.roots.read().unwrap_or_else(PoisonError::into_inner)
    }

    fn write(&self) -> std::sync::RwLockWriteGuard<'_, Vec<Root>> {
        self.roots.write().unwrap_or_else(PoisonError::into_inner)
    }

    /// `action` also gets the closest checkout around the folder.
    fn with_folder<T>(&self, path: &str, action: impl FnOnce(&Folder, Option<&Checkout>) -> T) -> Option<T> {
        let roots = self.read();
        let (mut folder, rest) = roots.iter().find_map(|root| Some((&root.folder, below(path, &root.path)?)))?;
        let mut checkout = folder.checkout.as_deref();
        for name in rest.split(SEPARATOR).filter(|name| !name.is_empty()) {
            folder = folder.folders.iter().find(|child| &*child.name == name)?;
            checkout = folder.checkout.as_deref().or(checkout);
        }
        Some(action(folder, checkout))
    }

    fn change_folder(&self, path: &str, action: impl FnOnce(&mut Folder)) {
        let mut roots = self.write();
        let found = roots.iter_mut().find_map(|root| {
            let rest = below(path, &root.path)?;
            Some((&mut root.folder, rest))
        });
        let Some((mut folder, rest)) = found else { return };
        for name in rest.split(SEPARATOR).filter(|name| !name.is_empty()) {
            let Some(child) = folder.folders.iter_mut().find(|child| &*child.name == name) else { return };
            folder = child;
        }
        action(folder);
    }
}

impl Folder {
    fn empty(name: &str) -> Self {
        Self {
            name: name.into(),
            folded: fold(name).into(),
            files: Names::default(),
            folders: Vec::new(),
            is_closed: false,
            is_unreadable: false,
            checkout: None,
        }
    }

    fn scan(path: &str, name: &str, rules: &IndexRules) -> Self {
        let mut folder = Self::empty(name);
        match list(path, rules) {
            Ok(Listing { files, folders, checkout }) => {
                folder.files = files;
                folder.checkout = checkout;
                folder.folders = folders.iter().map(|key| Self::scan_child(path, key, rules)).collect();
            }
            Err(error) => folder.is_unreadable = error.kind() == io::ErrorKind::PermissionDenied,
        }
        folder
    }

    fn scan_child(parent: &str, (name, is_closed): &(String, bool), rules: &IndexRules) -> Self {
        if *is_closed {
            return Self { is_closed: true, ..Self::empty(name) };
        }
        Self::scan(&format!("{parent}/{name}"), name, rules)
    }

    fn key(&self) -> (String, bool) {
        (self.name.to_string(), self.is_closed)
    }

    fn len(&self) -> usize {
        self.files.len() + self.folders.iter().map(|folder| 1 + folder.len()).sum::<usize>()
    }

    fn add_unreadable(&self, path: &str, found: &mut Vec<String>) {
        if self.is_unreadable {
            found.push(path.to_owned());
        }
        for folder in &self.folders {
            folder.add_unreadable(&format!("{path}/{}", folder.name), found);
        }
    }
}

impl Names {
    fn new(names: &[String]) -> Self {
        Self::joined(names.join("/"))
    }

    fn joined(original: String) -> Self {
        let folded = fold(&original);
        let folded = (folded != original).then(|| folded.into());
        Self { original: original.into(), folded }
    }

    fn len(&self) -> usize {
        if self.original.is_empty() { 0 } else { self.original.split(SEPARATOR).count() }
    }

    fn get(&self, index: usize) -> &str {
        self.original.split(SEPARATOR).nth(index).unwrap_or_default()
    }

    fn folded(&self) -> &str {
        self.folded.as_deref().unwrap_or(&self.original)
    }

    /// Calls `action` with the position and folded form of each match.
    fn find<'a>(&'a self, finder: &memmem::Finder, mut action: impl FnMut(usize, &'a str)) {
        let text = self.folded();
        let bytes = text.as_bytes();
        let (mut from, mut index) = (0, 0);
        while let Some(hit) = finder.find(&bytes[from..]) {
            let hit = from + hit;
            index += memchr::memchr_iter(b'/', &bytes[from..hit]).count();
            let start = memrchr(b'/', &bytes[..hit]).map_or(0, |i| i + 1);
            let end = memchr(b'/', &bytes[hit..]).map_or(bytes.len(), |i| hit + i);
            action(index, &text[start..end]);
            if end == bytes.len() {
                break;
            }
            from = end + 1;
            index += 1;
        }
    }
}

impl Found<'_> {
    fn is_empty(&self) -> bool {
        self.folders.is_empty() && self.files.is_empty()
    }
}

/// All folders, each after its parent.
fn visit(roots: &[Root]) -> Vec<Visited<'_>> {
    let mut visited = Vec::new();
    for root in roots {
        let mut next = vec![(&root.folder, None, None)];
        while let Some((folder, parent, around)) = next.pop() {
            let index = visited.len();
            let checkout = folder.checkout.as_deref().or(around);
            visited.push(Visited { folder, parent, root: &root.path, checkout });
            next.extend(folder.folders.iter().map(|child| (child, Some(index), checkout)));
        }
    }
    visited
}

/// Splits the folders among threads. `search` gets a part of them and the
/// index of the first.
fn in_parallel<'a>(
    visited: &[Visited<'a>], search: impl Fn(&[Visited<'a>], usize) -> Found<'a> + Sync,
) -> Found<'a> {
    /// More only fight over memory.
    const MAX_THREADS: usize = 8;
    /// Starting a thread costs more than searching fewer.
    const MIN_FOLDERS: usize = 2000;
    let threads = thread::available_parallelism().map_or(1, |count| count.get().min(MAX_THREADS));
    let size = visited.len().div_ceil(threads).max(MIN_FOLDERS);
    let search = &search;
    thread::scope(|scope| {
        let parts: Vec<_> = visited
            .chunks(size)
            .enumerate()
            .map(|(part, folders)| scope.spawn(move || search(folders, part * size)))
            .collect();
        let mut all = Found::default();
        for part in parts {
            let found = part.join().expect("searching never panics");
            all.folders.extend(found.folders);
            all.files.extend(found.files);
        }
        all
    })
}

/// Names that contain what was typed.
fn literal_matches<'a>(query: &str, visited: &[Visited<'a>], first: usize) -> Found<'a> {
    let mut found = Found::default();
    for (first, folders, query) in by_checkout(query, visited, first) {
        let finder = memmem::Finder::new(query.longest_word());
        for (index, Visited { folder, checkout, .. }) in (first..).zip(folders) {
            let is_in_worktree = checkout.is_some_and(Checkout::is_worktree);
            if let Some(score) = query.score(&folder.folded) {
                keep(&mut found.folders, Match { score, folded: &folder.folded, file: None, folder: index, is_in_worktree });
            }
            folder.files.find(&finder, |file, folded| {
                if let Some(score) = query.score(folded) {
                    keep(&mut found.files, Match { score, folded, file: Some(file), folder: index, is_in_worktree });
                }
            });
        }
    }
    found
}

/// Names that resemble what was typed.
fn guesses<'a>(query: &str, visited: &[Visited<'a>], first: usize) -> Found<'a> {
    let mut found = Found::default();
    for (first, folders, query) in by_checkout(query, visited, first) {
        let Some(mut guess) = query.guess() else { continue };
        for (index, Visited { folder, checkout, .. }) in (first..).zip(folders) {
            let is_in_worktree = checkout.is_some_and(Checkout::is_worktree);
            if let Some(score) = guess.score(&folder.folded) {
                keep(&mut found.folders, Match { score, folded: &folder.folded, file: None, folder: index, is_in_worktree });
            }
            for (file, folded) in folder.files.folded().split(SEPARATOR).enumerate() {
                if let Some(score) = guess.score(folded) {
                    keep(&mut found.files, Match { score, folded, file: Some(file), folder: index, is_in_worktree });
                }
            }
        }
    }
    found
}

/// Neighboring folders of the same checkout, with the index of the first and
/// what to look for in them.
fn by_checkout<'v, 'a, 'q>(
    query: &'q str, visited: &'v [Visited<'a>], first: usize,
) -> impl Iterator<Item = (usize, &'v [Visited<'a>], FileQuery<'q>)> {
    let is_same = |a: &Visited, b: &Visited| a.checkout.map(std::ptr::from_ref) == b.checkout.map(std::ptr::from_ref);
    visited.chunk_by(is_same).scan(first, move |next, folders| {
        let first = std::mem::replace(next, *next + folders.len());
        let names = folders[0].checkout.map(Checkout::names);
        Some((first, folders, FileQuery::new(query, names.as_deref())))
    })
}

fn list(path: &str, rules: &IndexRules) -> io::Result<Listing> {
    let mut files = Vec::new();
    let mut folders = Vec::new();
    let mut is_project = false;
    let mut is_checkout = false;
    for entry in fs::read_dir(path)?.flatten() {
        // Names that aren't valid Unicode can't be typed either.
        let Ok(name) = entry.file_name().into_string() else { continue };
        is_checkout |= name == ".git";
        is_project |= rules.project_files.contains(&name);
        if name.starts_with('.') {
            continue;
        }
        // Links count as files, so that a loop can't trap the scan.
        if !entry.file_type().is_ok_and(|kind| kind.is_dir()) {
            files.push(name);
            continue;
        }
        let extension = Path::new(&name).extension().and_then(|extension| extension.to_str()).unwrap_or_default();
        if rules.packages.contains(extension) {
            files.push(name);
        } else if !rules.skipped_extensions.contains(extension) {
            folders.push(name);
        }
    }
    folders.retain(|name| !rules.skipped_paths.contains(&format!("{path}/{name}")));
    let folders = folders
        .into_iter()
        .map(|name| {
            let is_closed =
                rules.generated.contains(&name) || (is_project && rules.generated_in_projects.contains(&name));
            (name, is_closed)
        })
        .collect();
    let checkout = if is_checkout { Checkout::at(Path::new(path)).map(Box::new) } else { None };
    Ok(Listing { files: Names::new(&files), folders, checkout })
}

/// Best first.
fn order(a: &Match, b: &Match) -> Ordering {
    b.score
        .total_cmp(&a.score)
        .then_with(|| a.folded.len().cmp(&b.folded.len()))
        .then_with(|| a.folded.cmp(b.folded))
        .then_with(|| a.is_in_worktree.cmp(&b.is_in_worktree))
        .then_with(|| a.folder.cmp(&b.folder))
}

/// Adds a match and now and then drops the worst.
fn keep<'a>(matches: &mut Vec<Match<'a>>, new: Match<'a>) {
    if matches.len() == MAX_KEPT * 2 {
        matches.select_nth_unstable_by(MAX_KEPT, order);
        matches.truncate(MAX_KEPT);
    }
    matches.push(new);
}

/// The best matches first, at most `limit`, and not too many of one name.
fn best(mut matches: Vec<Match>, limit: usize) -> Vec<Match> {
    matches.sort_unstable_by(order);
    let mut copies: HashMap<&str, usize> = HashMap::new();
    matches
        .into_iter()
        .filter(|found| {
            let count = copies.entry(found.folded).or_default();
            *count += 1;
            *count <= MAX_SAME_NAME
        })
        .take(limit)
        .collect()
}

fn path_of(visited: &[Visited], index: usize) -> String {
    let mut names = Vec::new();
    let mut current = index;
    while let Some(parent) = visited[current].parent {
        names.push(&*visited[current].folder.name);
        current = parent;
    }
    let mut path = visited[index].root.to_owned();
    for name in names.iter().rev() {
        path.push(SEPARATOR);
        path.push_str(name);
    }
    path
}

/// The rest of `path` below `root`, or `None` if it is elsewhere.
fn below<'a>(path: &'a str, root: &str) -> Option<&'a str> {
    path.strip_prefix(root).filter(|rest| rest.is_empty() || rest.starts_with(SEPARATOR))
}

#[cfg(test)]
pub(crate) mod tests {
    use super::*;

    /// A folder on disk that is deleted when the test ends.
    pub(crate) struct Disk(String);

    impl Disk {
        pub(crate) fn new(name: &str, files: &[&str]) -> Self {
            let path = std::env::temp_dir().join(format!("sift-index-{name}-{}", std::process::id()));
            let _ = fs::remove_dir_all(&path);
            fs::create_dir_all(&path).unwrap();
            let disk = Self(path.to_str().unwrap().to_owned());
            files.iter().for_each(|file| disk.add(file));
            disk
        }

        /// Creates a file, or a folder if `path` ends in a slash.
        fn add(&self, path: &str) {
            let full = self.path(path);
            if path.ends_with('/') {
                return fs::create_dir_all(full).unwrap();
            }
            fs::create_dir_all(Path::new(&full).parent().unwrap()).unwrap();
            fs::write(full, "").unwrap();
        }

        pub(crate) fn path(&self, path: &str) -> String {
            format!("{}/{path}", self.0)
        }

        fn index(&self) -> FileIndex {
            let set = |names: &[&str]| names.iter().map(|name| name.to_string()).collect();
            let index = FileIndex::new(vec![self.0.clone()], IndexRules {
                generated: set(&["node_modules"]),
                generated_in_projects: set(&["build"]),
                project_files: set(&[".git", "package.json"]),
                packages: set(&["numbers"]),
                skipped_extensions: set(&["app"]),
                skipped_paths: HashSet::from([self.path("Library")]),
            });
            index.scan();
            index
        }
    }

    impl Drop for Disk {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    /// Paths below the root, folders with a slash at the end.
    fn found(disk: &Disk, index: &FileIndex, query: &str) -> Vec<String> {
        let line = |item: Item| {
            assert_eq!(index.get(&item.path).as_ref(), Some(&item));
            let path = item.path.strip_prefix(&format!("{}/", disk.0)).unwrap().to_owned();
            if item.is_folder { path + "/" } else { path }
        };
        index.search(query, 20).into_iter().map(line).collect()
    }

    #[test]
    fn finds_names_best_first() {
        let disk = Disk::new("names", &["a/Report.pdf", "b/my report.txt", "xreport", "Reports/x", "Müller.txt", "Mu\u{308}ll/x"]);
        let index = disk.index();
        assert_eq!(found(&disk, &index, "report"), ["Reports/", "a/Report.pdf", "b/my report.txt", "xreport"]);
        for query in ["müll", "mull", "MU\u{308}LL"] {
            assert_eq!(index.search(query, 20).len(), 2, "{query}");
        }
        for query in ["", "r", "a/r", "t/x", "nothing"] {
            assert_eq!(index.search(query, 20), [], "{query}");
        }
        assert_eq!(index.get(&disk.path("a/none")), None);
        assert_eq!(index.len(), 10);
    }

    #[test]
    fn leaves_out_clutter() {
        let disk = Disk::new("clutter", &[
            "p/package.json", "p/build/find1", "p/node_modules/find2", "p/src/find3", "home/build/find4", ".hidden/find5",
            ".find6", "Library/find7", "X.app/find8", "find9.numbers/find10",
        ]);
        let index = disk.index();
        assert_eq!(found(&disk, &index, "find"), ["p/src/find3", "home/build/find4", "find9.numbers"]);
        // The folders themselves can still be found.
        assert_eq!(found(&disk, &index, "build").len(), 2);
        assert_eq!(found(&disk, &index, "node_mod"), ["p/node_modules/"]);
    }

    #[test]
    fn follows_changes() {
        let disk = Disk::new("changes", &["a/one.txt", "a/sub/two.txt", "p/build/three.txt"]);
        let index = disk.index();
        disk.add("a/new/deep/four.txt");
        fs::remove_file(disk.path("a/one.txt")).unwrap();
        fs::remove_dir_all(disk.path("a/sub")).unwrap();
        assert_eq!(found(&disk, &index, "one"), ["a/one.txt"]);
        index.update(&[disk.path("a/"), disk.path("a/sub/"), disk.path("nowhere")], false);
        assert_eq!(found(&disk, &index, "four"), ["a/new/deep/four.txt"]);
        assert!(found(&disk, &index, "one").is_empty() && found(&disk, &index, "two").is_empty());
        // Becoming a project closes the build folder, and changes in there are ignored.
        assert_eq!(found(&disk, &index, "three"), ["p/build/three.txt"]);
        disk.add("p/package.json");
        index.update(&[disk.path("p")], false);
        index.update(&[disk.path("p/build")], false);
        assert!(found(&disk, &index, "three").is_empty());
        disk.add("a/new/deep/er/five.txt");
        index.update(&[disk.0.clone()], false);
        assert!(found(&disk, &index, "five").is_empty());
        index.update(&[disk.0.clone()], true);
        assert_eq!(found(&disk, &index, "five"), ["a/new/deep/er/five.txt"]);
        assert_eq!(index.len(), disk.index().len());
    }

    #[test]
    fn guesses_if_nothing_matches() {
        let disk = Disk::new("guesses", &["a/package.json", "json for a package.txt", "README.md"]);
        let index = disk.index();
        assert_eq!(found(&disk, &index, "json package"), ["a/package.json", "json for a package.txt"]);
        assert_eq!(found(&disk, &index, "raedme"), ["README.md"]);
        assert_eq!(found(&disk, &index, "pkgjsn"), ["a/package.json"]);
        assert_eq!(found(&disk, &index, "pakcage json"), ["a/package.json"]);
        assert!(found(&disk, &index, "rdm").is_empty());
    }

    #[test]
    fn knows_the_checkout() {
        let disk = Disk::new("checkouts", &["app/.git/worktrees/one/x", "app/src/main.rs", "app-one/src/main.rs", "main.rs"]);
        fs::write(disk.path("app/.git/worktrees/one/commondir"), "../..").unwrap();
        let index = disk.index();
        assert_eq!(found(&disk, &index, "one main"), Vec::<String>::new());
        fs::write(disk.path("app-one/.git"), "gitdir: ../app/.git/worktrees/one").unwrap();
        index.update(&[disk.path("app-one")], false);
        assert_eq!(found(&disk, &index, "one main"), ["app-one/src/main.rs"]);
        assert_eq!(found(&disk, &index, "one mian.rs"), ["app-one/src/main.rs"]);
        assert_eq!(found(&disk, &index, "app main"), ["app/src/main.rs", "app-one/src/main.rs"]);
        let copies = index.search("main", 9);
        assert_eq!(copies.len(), 3);
        assert!(copies[2].checkout.as_ref().is_some_and(Checkout::is_worktree));
        let file = std::env::temp_dir().join(format!("sift-checkouts-{}.index", std::process::id()));
        index.save(&file).unwrap();
        let loaded = FileIndex::new(vec![disk.0.clone()], index.rules.clone());
        loaded.load(&file).unwrap();
        fs::remove_file(&file).unwrap();
        assert_eq!(loaded.search("main", 9), index.search("main", 9));
    }

    #[test]
    fn remembers_what_it_read() {
        let disk = Disk::new("saved", &["a/Müller.txt", "a/b/two.txt", "p/package.json", "p/build/x"]);
        let index = disk.index();
        let file = std::env::temp_dir().join(format!("sift-saved-{}.index", std::process::id()));
        index.save(&file).unwrap();
        index.save(&file).unwrap();
        let empty = |rules: IndexRules| FileIndex::new(vec![disk.0.clone()], rules);
        let loaded = empty(index.rules.clone());
        loaded.load(&file).unwrap();
        assert_eq!(loaded.len(), index.len());
        for query in ["muller", "two", "build", "x"] {
            assert_eq!(found(&disk, &loaded, query), found(&disk, &index, query), "{query}");
        }
        assert!(empty(IndexRules::default()).load(&file).is_err());
        let bytes = fs::read(&file).unwrap();
        fs::write(&file, &bytes[..bytes.len() - 1]).unwrap();
        assert!(empty(index.rules.clone()).load(&file).is_err());
        fs::remove_file(&file).unwrap();
    }

    #[test]
    fn limits_copies_of_one_name() {
        let names: Vec<String> = (0..30).map(|i| format!("{i}/same.txt")).chain(["same but longer.txt".into()]).collect();
        let disk = Disk::new("copies", &names.iter().map(String::as_str).collect::<Vec<_>>());
        let found = found(&disk, &disk.index(), "same");
        assert_eq!(found.len(), MAX_SAME_NAME + 1);
        assert!(found.contains(&"same but longer.txt".to_owned()));
    }
}
