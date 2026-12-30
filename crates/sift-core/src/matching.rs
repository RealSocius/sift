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
/// Files only: every word is in the name, but not as typed.
const WORDS: f64 = 500.0;
/// Puts a file named like the whole query first.
const CHECKOUT_PENALTY: f64 = 10.0;
const FUZZY_BASE: f64 = 300.0;
const FUZZY_RANGE: f64 = 400.0;
const TYPO: f64 = 250.0;
/// A typo is the better guess for a file: long names contain most letters.
const FILE_TYPO: f64 = 240.0;
const FILE_FUZZY: f64 = 110.0;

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
        self.fuzzy(name)
            .map(|ratio| FUZZY_BASE + FUZZY_RANGE * ratio)
            .or_else(|| self.typos(&name_chars, &starts).map(|count| TYPO / count as f64))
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

    /// Whether the user most likely means the app with this name, and doesn't
    /// type something that only resembles it. Stricter than `score`.
    pub fn means(&self, name: &str) -> bool {
        let lower = name.to_lowercase();
        literal(&self.text, &lower).is_some() || self.abbreviates(name) || self.misspells(&lower)
    }

    /// Whether it puts together the starts of words, as in "vscode" or "gitdesk".
    fn abbreviates(&self, name: &str) -> bool {
        let typed: Vec<char> = self.chars.iter().copied().filter(|c| !c.is_whitespace()).collect();
        let name: Vec<char> = name.chars().collect();
        // Also where a capital follows a small letter, as in "GitHub".
        let is_start = |i: usize| {
            name[i].is_alphanumeric()
                && (i == 0 || !name[i - 1].is_alphanumeric() || name[i].is_uppercase() && name[i - 1].is_lowercase())
        };
        let same = |i: usize, typed: char| name[i].to_lowercase().eq([typed]);
        // Where in the name the letters typed so far can end.
        let mut ends: Vec<usize> = Vec::new();
        for (count, &letter) in typed.iter().enumerate() {
            let follows = |i: usize| ends.iter().any(|&end| i == end + 1 || i > end && is_start(i));
            ends = (0..name.len())
                .filter(|&i| same(i, letter) && if count == 0 { is_start(i) } else { follows(i) })
                .collect();
        }
        typed.len() > 1 && !ends.is_empty()
    }

    /// Whether it is one typo away from a word of `name`, which must be
    /// lowercase, or from the start of one. People rarely get the first letter
    /// wrong, and "wetter" isn't Better Display. A long word is distinct enough
    /// for more, so that "kalender" is Calendar.
    fn misspells(&self, name: &str) -> bool {
        const MIN_LENGTH: usize = 4;
        const LONG: usize = 8;
        if self.chars.len() < MIN_LENGTH {
            return false;
        }
        // "slak" is Slack, but "kino" isn't the start of Kindle.
        let has_to_be_whole = self.chars.len() == MIN_LENGTH;
        name.split(|c: char| !c.is_alphanumeric()).filter(|word| !word.is_empty()).any(|word| {
            let word: Vec<char> = word.chars().collect();
            let distances = distances(&self.chars, &word);
            let to_whole = distances[word.len()];
            let closest = if has_to_be_whole { to_whole } else { distances.into_iter().min().unwrap_or(to_whole) };
            word[0] == self.chars[0] && closest <= 1 || self.chars.len() >= LONG && to_whole <= 2
        })
    }

    /// How close to a perfect match it is, up to 1.
    fn fuzzy(&mut self, name: &str) -> Option<f64> {
        // Original case, so "vsc" earns camel-case and word-start bonuses.
        let haystack: Vec<char> = name.chars().collect();
        let raw = self
            .matcher
            .fuzzy_match(Utf32Str::Unicode(&haystack), Utf32Str::Unicode(&self.chars))?;
        let ratio = (f64::from(raw) / self.perfect).min(1.0);
        (ratio >= MIN_FUZZY_RATIO).then_some(ratio)
    }

    /// How many typos away the closest word of `name` is, at least 1.
    fn typos(&self, name: &[char], starts: &[usize]) -> Option<usize> {
        let allowed = allowed_typos(self.chars.len())?;
        let distance = starts
            .iter()
            .map(|&start| reachable(&self.chars, &name[start..]))
            // Each missing letter is a typo. This is much faster to check.
            .filter(|text| missing(&self.chars, text) <= allowed)
            .map(|text| prefix_distance(&self.chars, text))
            .min()?;
        (distance <= allowed).then_some(distance.max(1))
    }
}

/// Scores a file name; both must come from `fold`. Only what was typed counts,
/// though its words may be in any order. For less, see `FileGuess`.
fn file_score(query: &str, name: &str) -> Option<f64> {
    if query.is_empty() {
        return None;
    }
    let score = literal(query, name)
        .or_else(|| name.contains(query).then_some(SUBSTRING))
        .or_else(|| query.split_whitespace().all(|word| name.contains(word)).then_some(WORDS))?;
    Some(score - FILE_PENALTY)
}

/// What to look for among the files of one checkout. Words that name the
/// checkout don't have to be in the file name: "sift readme" finds its README.
pub struct FileQuery<'a> {
    query: &'a str,
    /// `query` without those words, if there are any.
    rest: Option<String>,
}

impl<'a> FileQuery<'a> {
    /// Both must come from `fold`. `checkout` holds its names, if there is one.
    pub fn new(query: &'a str, checkout: Option<&str>) -> Self {
        Self { query, rest: checkout.and_then(|names| without_names(query, names)) }
    }

    /// `name` must come from `fold`.
    pub fn score(&self, name: &str) -> Option<f64> {
        let in_checkout = self.rest.as_ref().and_then(|rest| Some(file_score(rest, name)? - CHECKOUT_PENALTY));
        file_score(self.query, name).into_iter().chain(in_checkout).max_by(f64::total_cmp)
    }

    /// Whether the user most likely means the file with this name, which must
    /// come from `fold`. Some file nearly always has a given word in its name,
    /// so its name has to start with it. If all of several words are there,
    /// that is no accident.
    pub fn means(&self, name: &str) -> bool {
        let means = |query: &str| {
            let is_several = query.contains(char::is_whitespace);
            file_score(query, name).is_some_and(|score| score >= PREFIX - FILE_PENALTY || is_several)
        };
        means(self.query) || self.rest.as_deref().is_some_and(means)
    }

    /// Every match contains it, and few other names do.
    pub fn longest_word(&self) -> &str {
        self.required().split_whitespace().max_by_key(|word| word.len()).unwrap_or_default()
    }

    /// `None` if it is too short to guess.
    pub fn guess(&self) -> Option<FileGuess> {
        FileGuess::new(self.required())
    }

    fn required(&self) -> &str {
        self.rest.as_deref().unwrap_or(self.query)
    }
}

/// `None` if that changes nothing or leaves nothing.
fn without_names(query: &str, names: &str) -> Option<String> {
    let (named, rest): (Vec<&str>, Vec<&str>) =
        query.split_whitespace().partition(|word| literal(word, names).is_some());
    (!named.is_empty() && !rest.is_empty()).then(|| rest.join(" "))
}

/// Finds file names despite typos and left-out letters. There are so many
/// files that this is only useful if nothing contains what was typed.
pub struct FileGuess {
    query: Query,
    letters: u64,
    allowed_typos: u32,
}

impl FileGuess {
    /// `None` if `query`, which must come from `fold`, is too short to guess.
    fn new(query: &str) -> Option<Self> {
        let joined: String = query.split_whitespace().collect();
        let allowed_typos = allowed_typos(joined.chars().count())? as u32;
        Some(Self { letters: letters(joined.bytes().map(u32::from)), query: Query::new(&joined), allowed_typos })
    }

    /// `name` must come from `fold`.
    pub fn score(&mut self, name: &str) -> Option<f64> {
        // Rules out most names at a fraction of the cost.
        if (self.letters & !letters(name.bytes().map(u32::from))).count_ones() > self.allowed_typos {
            return None;
        }
        let name_chars: Vec<char> = name.chars().collect();
        self.query
            .typos(&name_chars, &word_starts(&name_chars))
            .map(|count| FILE_TYPO / count as f64)
            .or_else(|| self.query.fuzzy(name).map(|ratio| FILE_FUZZY * ratio))
    }
}

/// Whether a score from `FileGuess` stands for a typo, not just for letters that
/// occur somewhere in the name.
pub fn is_typo(score: f64) -> bool {
    score > FILE_FUZZY
}

/// A set of characters. Some share a bit.
fn letters(characters: impl Iterator<Item = u32>) -> u64 {
    characters.fold(0, |set, character| set | 1 << (character & 63))
}

/// At least this many characters of `query` aren't in `text`.
fn missing(query: &[char], text: &[char]) -> usize {
    let set = |characters: &[char]| letters(characters.iter().map(|&character| character.into()));
    (set(query) & !set(text)).count_ones() as usize
}

/// `None` if a query of this length is too short for typos.
fn allowed_typos(length: usize) -> Option<usize> {
    match length {
        0..=3 => None,
        4..=7 => Some(1),
        _ => Some(2),
    }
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

/// The start of `text`. A prefix longer than this costs more edits than we
/// ever allow.
fn reachable<'a>(query: &[char], text: &'a [char]) -> &'a [char] {
    &text[..text.len().min(query.len() + 2)]
}

/// Fewest edits that turn `query` into some prefix of `text`.
fn prefix_distance(query: &[char], text: &[char]) -> usize {
    distances(query, text).into_iter().min().unwrap_or(query.len())
}

/// Fewest edits (insert, delete, substitute, swap neighbours) that turn
/// `query` into each prefix of `text`, from the empty one to all of it.
fn distances(query: &[char], text: &[char]) -> Vec<usize> {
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
    last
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
    fn tells_what_is_meant_from_what_is_similar() {
        let means = |query: &str, name: &str| Query::new(query).means(name);
        for (query, name) in [
            ("vsc", "Visual Studio Code"),
            ("vscode", "Visual Studio Code"),
            ("visual code", "Visual Studio Code"),
            ("gitdesk", "GitHub Desktop"),
            ("ghd", "GitHub Desktop"),
            ("sfaari", "Safari"),
            ("claendar", "Calendar"),
            ("slak", "Slack"),
            ("chorme", "Google Chrome"),
            ("kalender", "Calendar"),
            ("visaul", "Visual Studio Code"),
        ] {
            assert!(means(query, name), "{query} -> {name}");
        }
        for (query, name) in [
            ("wetter", "BetterDisplay"),
            ("kino", "Kindle"),
            ("cal", "ChatGPT Classic"),
            ("tailwind", "Tailscale"),
            ("calories", "Calendar"),
            ("how to center a div", "Host Center"),
            ("", "Mail"),
        ] {
            assert!(!means(query, name), "{query} -> {name}");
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
        let file = |query: &str, name: &str| file_score(&fold(query), &fold(name));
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
    fn words_may_name_the_checkout() {
        let score = |query: &str, name: &str| FileQuery::new(query, Some("sift-lucky-albatross")).score(name);
        assert!(score("albatross readme", "readme.md") > score("albatross md", "readme.md"));
        assert!(score("sift readme", "sift readme.md") > score("sift readme", "readme.md"));
        assert_eq!(score("sift lucky", "readme.md"), None);
        assert_eq!(score("ross readme", "readme.md"), None);
        assert_eq!(FileQuery::new("sift readme", None).score("readme.md"), None);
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
