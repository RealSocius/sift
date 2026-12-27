//! Scores how well a query matches a name.
//!
//! Scores sit in bands so the order stays predictable: exact, then prefix,
//! then start of a later word, then fuzzy, then typo. Usage adds a boost on
//! top (see `usage`), which can lift a result past any band except exact.

use nucleo_matcher::{Config, Matcher, Utf32Str};
use unicode_normalization::{UnicodeNormalization, char::is_combining_mark};

const EXACT: f64 = 1200.0;
const PREFIX: f64 = 900.0;
const WORD_PREFIX: f64 = 800.0;
/// Files only.
const SUBSTRING: f64 = 550.0;
const FUZZY_BASE: f64 = 300.0;
const FUZZY_RANGE: f64 = 400.0;
const TYPO: f64 = 250.0;

/// Whether an app is more than a guess: the query stands in its name as typed,
/// or usage lifts a fuzzy or typo match just as high.
pub fn is_confident(score: f64) -> bool {
    score >= WORD_PREFIX
}

/// Whether the query is the whole name. Usage never lifts other matches here.
pub fn is_exact(score: f64) -> bool {
    score >= EXACT
}

/// Puts an app ahead of a file that matches equally well.
const FILE_PENALTY: f64 = 150.0;

/// Fuzzy matches scoring below this share of a perfect match are noise:
/// the letters are present but scattered.
const MIN_FUZZY_RATIO: f64 = 0.5;

/// A query prepared once and matched against many names.
pub struct Query {
    text: String,
    folded: String,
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
        Self { folded: fold(&text), text, chars, perfect, matcher }
    }

    /// Scores an app name. Higher is better; `None` means no match.
    pub fn score(&mut self, name: &str) -> Option<f64> {
        let lower = name.to_lowercase();
        if let Some(score) = literal(&self.text, &lower) {
            return Some(score);
        }
        if self.chars.is_empty() {
            return None;
        }
        let name_chars: Vec<char> = lower.chars().collect();
        let starts = word_starts(&name_chars);
        self.fuzzy(name).or_else(|| self.typo(&name_chars, &starts))
    }

    /// Scores a file name, ignoring accents.
    pub fn score_file(&self, name: &str) -> Option<f64> {
        file_score(&self.folded, &fold(name))
    }

    /// Scores the name of a settings page. Guesses would only get in the way,
    /// and so would single letters.
    pub fn score_setting(&self, name: &str) -> Option<f64> {
        if self.chars.len() < 2 {
            return None;
        }
        let lower = name.to_lowercase();
        // "wifi" finds "Wi-Fi".
        literal(&self.text, &lower).or_else(|| literal(&self.text, &lower.replace('-', "")))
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

/// Scores a file name; both must come from `fold`. Only literal matches count,
/// because there are too many files for guesses to be useful.
pub fn file_score(query: &str, name: &str) -> Option<f64> {
    let score =
        literal(query, name).or_else(|| (!query.is_empty() && name.contains(query)).then_some(SUBSTRING))?;
    Some(score - FILE_PENALTY)
}

/// Lowercase and without accents. Also makes the two ways to store "ü" equal,
/// both of which occur in file names.
pub fn fold(text: &str) -> String {
    if text.is_ascii() {
        return text.to_ascii_lowercase();
    }
    text.nfd().filter(|c| !is_combining_mark(*c)).collect::<String>().to_lowercase()
}

/// Exact, prefix and word-prefix matches. Both must be lowercase.
fn literal(query: &str, name: &str) -> Option<f64> {
    if query.is_empty() {
        return None;
    }
    if name == query {
        return Some(EXACT);
    }
    if name.starts_with(query) {
        return Some(PREFIX);
    }
    let at_word_start = name.match_indices(query).any(|(i, _)| {
        name[..i].chars().next_back().is_none_or(|before| !before.is_alphanumeric())
    });
    at_word_start.then_some(WORD_PREFIX)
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
    fn files_match_literally_and_rank_below_apps() {
        let file = |query: &str, name: &str| Query::new(query).score_file(name);
        let exact = file("main.rs", "main.rs").unwrap();
        let prefix = file("main", "main.rs").unwrap();
        let word = file("main", "the-main.rs").unwrap();
        let inside = file("main", "domain.rs").unwrap();
        assert!(exact > prefix && prefix > word && word > inside);
        assert!(prefix < score("main", "Mainstage").unwrap());
        assert_eq!(file("mian", "main.rs"), None);
        assert_eq!(file("", "main.rs"), None);
    }

    #[test]
    fn no_boost_beats_an_exact_match() {
        let best_inexact = score("code", "CodeRunner").unwrap() + crate::usage::MAX_BOOST;
        assert!(score("code", "Code").unwrap() > best_inexact);
    }

    #[test]
    fn handles_non_ascii() {
        assert_eq!(score("éd", "Éditeur"), Some(PREFIX));
    }
}
