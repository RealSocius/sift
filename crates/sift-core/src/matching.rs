//! Scores how well a query matches a name.
//!
//! Scores sit in bands so the order stays predictable: exact, then prefix,
//! then start of a later word, then fuzzy, then typo. Usage signals will be
//! added on top, and may lift a result across bands.

use nucleo_matcher::{Config, Matcher, Utf32Str};

const EXACT: f64 = 1000.0;
const PREFIX: f64 = 900.0;
const WORD_PREFIX: f64 = 800.0;
const FUZZY_BASE: f64 = 300.0;
const FUZZY_RANGE: f64 = 400.0;
const TYPO: f64 = 250.0;

/// Fuzzy matches scoring below this share of a perfect match are noise:
/// the letters are present but scattered.
const MIN_FUZZY_RATIO: f64 = 0.5;

/// A query prepared once and matched against many names.
pub struct Query {
    text: String,
    chars: Vec<char>,
    perfect: f64,
    matcher: Matcher,
}

impl Query {
    pub fn new(input: &str) -> Self {
        let text = input.trim().to_lowercase();
        let chars: Vec<char> = text.chars().collect();
        let mut matcher = Matcher::new(Config::DEFAULT);
        let perfect = matcher
            .fuzzy_match(Utf32Str::Unicode(&chars), Utf32Str::Unicode(&chars))
            .map_or(1.0, f64::from)
            .max(1.0);
        Self { text, chars, perfect, matcher }
    }

    /// Higher is better; `None` means no match.
    pub fn score(&mut self, name: &str) -> Option<f64> {
        if self.chars.is_empty() {
            return None;
        }
        let lower = name.to_lowercase();
        if lower == self.text {
            return Some(EXACT);
        }
        if lower.starts_with(&self.text) {
            return Some(PREFIX);
        }
        let name_chars: Vec<char> = lower.chars().collect();
        let starts = word_starts(&name_chars);
        if starts.iter().any(|&s| name_chars[s..].starts_with(&self.chars)) {
            return Some(WORD_PREFIX);
        }
        self.fuzzy(name).or_else(|| self.typo(&name_chars, &starts))
    }

    fn fuzzy(&mut self, name: &str) -> Option<f64> {
        // Original case, so "vsc" earns camel-case and word-start bonuses.
        let haystack: Vec<char> = name.chars().collect();
        let raw = self
            .matcher
            .fuzzy_match(Utf32Str::Unicode(&haystack), Utf32Str::Unicode(&self.chars))?;
        let ratio = (f64::from(raw) / self.perfect).min(1.0);
        (ratio >= MIN_FUZZY_RATIO).then_some(FUZZY_BASE + FUZZY_RANGE * ratio)
    }

    fn typo(&self, name: &[char], starts: &[usize]) -> Option<f64> {
        let allowed = match self.chars.len() {
            0..=3 => return None,
            4..=7 => 1,
            _ => 2,
        };
        let distance = starts
            .iter()
            .map(|&s| prefix_distance(&self.chars, &name[s..]))
            .min()?;
        (distance <= allowed).then(|| TYPO / distance.max(1) as f64)
    }
}

fn word_starts(name: &[char]) -> Vec<usize> {
    (0..name.len())
        .filter(|&i| name[i].is_alphanumeric() && (i == 0 || !name[i - 1].is_alphanumeric()))
        .collect()
}

/// Fewest edits (insert, delete, substitute, swap neighbours) that turn
/// `query` into some prefix of `text`.
fn prefix_distance(query: &[char], text: &[char]) -> usize {
    // A prefix longer than this costs more edits than we ever allow.
    let text = &text[..text.len().min(query.len() + 2)];
    let mut before_last: Vec<usize> = Vec::new();
    let mut last: Vec<usize> = (0..=text.len()).collect();
    for i in 1..=query.len() {
        let mut row = vec![i; text.len() + 1];
        for j in 1..=text.len() {
            let substitution = last[j - 1] + usize::from(query[i - 1] != text[j - 1]);
            row[j] = substitution.min(last[j] + 1).min(row[j - 1] + 1);
            if i > 1 && j > 1 && query[i - 1] == text[j - 2] && query[i - 2] == text[j - 1] {
                row[j] = row[j].min(before_last[j - 2] + 1);
            }
        }
        before_last = std::mem::replace(&mut last, row);
    }
    last.into_iter().min().unwrap_or(query.len())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn score(query: &str, name: &str) -> Option<f64> {
        Query::new(query).score(name)
    }

    #[test]
    fn bands_are_ordered() {
        let exact = score("code", "Code").unwrap();
        let prefix = score("code", "CodeRunner").unwrap();
        let word = score("code", "Visual Studio Code").unwrap();
        let fuzzy = score("vsc", "Visual Studio Code").unwrap();
        let typo = score("sfaari", "Safari").unwrap();
        assert!(exact > prefix && prefix > word && word > fuzzy && fuzzy > typo);
    }

    #[test]
    fn tolerates_typos() {
        for (query, name) in [
            ("sfaari", "Safari"),
            ("saferi", "Safari"),
            ("safarri", "Safari"),
            ("claendar", "Calendar"),
            ("fidner", "Finder"),
            ("visaul", "Visual Studio Code"),
        ] {
            assert!(score(query, name).is_some(), "{query} -> {name}");
        }
    }

    #[test]
    fn rejects_unrelated_names() {
        for (query, name) in [("safari", "Mail"), ("xyz", "Xcode"), ("mial", "Maps"), ("", "Mail")] {
            assert_eq!(score(query, name), None, "{query} -> {name}");
        }
    }

    #[test]
    fn handles_non_ascii() {
        assert_eq!(score("éd", "Éditeur"), Some(PREFIX));
    }
}
