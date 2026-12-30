//! Keeps an index in a file, so that it is there right after starting.
//!
//! The file starts with a header that says how the index was made. Then come
//! the folders, each followed by the ones it contains.

use std::{
    fs::{self, OpenOptions},
    io::{self, Write},
    os::unix::fs::OpenOptionsExt,
    path::Path,
};

use crate::git::Checkout;

use super::{Folder, IndexRules, Names, Root};

/// Change it with the format.
const FORMAT: &str = "sift-index-2";

const CLOSED: u8 = 1;
const UNREADABLE: u8 = 2;
const CHECKOUT: u8 = 4;

/// Replaces the file at once, so it is never half written. Only the user can
/// read it.
pub(super) fn save(roots: &[Root], rules: &IndexRules, path: &Path) -> io::Result<()> {
    let mut bytes = Vec::new();
    write_text(&mut bytes, &header(roots, rules));
    roots.iter().for_each(|root| write_folder(&mut bytes, &root.folder));
    let new = path.with_extension("new");
    // An existing file would keep its permissions.
    if let Err(error) = fs::remove_file(&new) {
        if error.kind() != io::ErrorKind::NotFound {
            return Err(error);
        }
    }
    OpenOptions::new().write(true).create_new(true).mode(0o600).open(&new)?.write_all(&bytes)?;
    fs::rename(new, path)
}

/// The folder of each root, or an error if the file was made for other
/// `roots` or `rules`.
pub(super) fn load(roots: &[Root], rules: &IndexRules, path: &Path) -> io::Result<Vec<Folder>> {
    let bytes = fs::read(path)?;
    let mut rest = bytes.as_slice();
    if read_text(&mut rest)? != header(roots, rules) {
        return Err(invalid("made with other rules"));
    }
    let folders = roots.iter().map(|_| read_folder(&mut rest)).collect::<io::Result<_>>()?;
    if rest.is_empty() { Ok(folders) } else { Err(invalid("too long")) }
}

fn header(roots: &[Root], rules: &IndexRules) -> String {
    let IndexRules { generated, generated_in_projects, project_files, packages, skipped_extensions, skipped_paths } =
        rules;
    let mut parts = vec![FORMAT.to_owned(), format!("{:?}", roots.iter().map(|root| &root.path).collect::<Vec<_>>())];
    for names in [generated, generated_in_projects, project_files, packages, skipped_extensions, skipped_paths] {
        let mut names: Vec<_> = names.iter().collect();
        names.sort();
        parts.push(format!("{names:?}"));
    }
    parts.join("\n")
}

fn write_folder(bytes: &mut Vec<u8>, folder: &Folder) {
    write_text(bytes, &folder.name);
    let checkout = folder.checkout.as_deref();
    bytes.push(
        u8::from(folder.is_closed) * CLOSED
            + u8::from(folder.is_unreadable) * UNREADABLE
            + u8::from(checkout.is_some()) * CHECKOUT,
    );
    if let Some(Checkout { repository, worktree, root }) = checkout {
        // No worktree has an empty name.
        [repository, worktree.as_deref().unwrap_or_default(), root].into_iter().for_each(|text| write_text(bytes, text));
    }
    write_text(bytes, &folder.files.original);
    write_number(bytes, folder.folders.len());
    folder.folders.iter().for_each(|child| write_folder(bytes, child));
}

fn read_folder(rest: &mut &[u8]) -> io::Result<Folder> {
    let name = read_text(rest)?;
    let flags = take(rest, 1)?[0];
    let checkout = if flags & CHECKOUT != 0 { Some(Box::new(read_checkout(rest)?)) } else { None };
    let files = Names::joined(read_text(rest)?.to_owned());
    let count = read_number(rest)?;
    Ok(Folder {
        files,
        folders: (0..count).map(|_| read_folder(rest)).collect::<io::Result<_>>()?,
        is_closed: flags & CLOSED != 0,
        is_unreadable: flags & UNREADABLE != 0,
        checkout,
        ..Folder::empty(name)
    })
}

fn read_checkout(rest: &mut &[u8]) -> io::Result<Checkout> {
    let repository = read_text(rest)?.to_owned();
    let worktree = Some(read_text(rest)?.to_owned()).filter(|name| !name.is_empty());
    Ok(Checkout { repository, worktree, root: read_text(rest)?.to_owned() })
}

fn write_text(bytes: &mut Vec<u8>, text: &str) {
    write_number(bytes, text.len());
    bytes.extend_from_slice(text.as_bytes());
}

fn read_text<'a>(rest: &mut &'a [u8]) -> io::Result<&'a str> {
    let length = read_number(rest)?;
    std::str::from_utf8(take(rest, length)?).map_err(|_| invalid("not text"))
}

fn write_number(bytes: &mut Vec<u8>, number: usize) {
    bytes.extend_from_slice(&number.to_le_bytes());
}

fn read_number(rest: &mut &[u8]) -> io::Result<usize> {
    let (number, left) = rest.split_first_chunk().ok_or_else(|| invalid("too short"))?;
    *rest = left;
    Ok(usize::from_le_bytes(*number))
}

fn take<'a>(rest: &mut &'a [u8], length: usize) -> io::Result<&'a [u8]> {
    let (taken, left) = rest.split_at_checked(length).ok_or_else(|| invalid("too short"))?;
    *rest = left;
    Ok(taken)
}

fn invalid(reason: &str) -> io::Error {
    io::Error::new(io::ErrorKind::InvalidData, format!("the saved index is {reason}"))
}
