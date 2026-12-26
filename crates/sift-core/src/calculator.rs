//! Arithmetic typed straight into the search bar.
//!
//! Grammar, loosest binding first:
//!   sum     = product (('+' | '-') product)*
//!   product = unary (('*' | '/') unary)*
//!   unary   = ('+' | '-') unary | power
//!   power   = atom ('^' unary)?
//!   atom    = number | '(' sum ')' | 'sqrt' '(' sum ')' | '√' atom

/// Bounds recursion so pasted input like "((((…" cannot overflow the stack.
const MAX_DEPTH: usize = 64;

/// Evaluates `input`, or returns `None` if it isn't a complete calculation.
/// A bare number is not a calculation: there is nothing to work out.
pub fn evaluate(input: &str) -> Option<f64> {
    let mut parser = Parser {
        chars: input.to_lowercase().chars().filter(|c| !c.is_whitespace()).collect(),
        pos: 0,
        depth: 0,
        operators: 0,
    };
    // Dropping whitespace must not glue "1 2" into 12.
    if has_split_number(input) {
        return None;
    }
    let value = parser.sum()?;
    let complete = parser.pos == parser.chars.len() && parser.operators > 0;
    (complete && value.is_finite()).then_some(value)
}

/// Formats to 15 significant digits, which hides binary noise (0.1 + 0.2).
pub fn format(value: f64) -> String {
    let rounded: f64 = format!("{value:.14e}").parse().unwrap_or(value);
    if rounded == 0.0 {
        return "0".into();
    }
    if (1e-6..1e15).contains(&rounded.abs()) {
        rounded.to_string()
    } else {
        format!("{rounded:e}")
    }
}

fn is_number_char(c: char) -> bool {
    c.is_ascii_digit() || c == '.'
}

fn has_split_number(input: &str) -> bool {
    let words: Vec<&str> = input.split_whitespace().collect();
    words
        .windows(2)
        .any(|pair| pair[0].ends_with(is_number_char) && pair[1].starts_with(is_number_char))
}

struct Parser {
    chars: Vec<char>,
    pos: usize,
    depth: usize,
    operators: usize,
}

impl Parser {
    fn peek(&self) -> Option<char> {
        self.chars.get(self.pos).copied()
    }

    fn sum(&mut self) -> Option<f64> {
        let mut left = self.product()?;
        while let Some(op @ ('+' | '-' | '−')) = self.peek() {
            self.pos += 1;
            self.operators += 1;
            let right = self.product()?;
            left = if op == '+' { left + right } else { left - right };
        }
        Some(left)
    }

    fn product(&mut self) -> Option<f64> {
        let mut left = self.unary()?;
        while let Some(op @ ('*' | '×' | '/' | '÷')) = self.peek() {
            self.pos += 1;
            self.operators += 1;
            let right = self.unary()?;
            left = if matches!(op, '*' | '×') { left * right } else { left / right };
        }
        Some(left)
    }

    fn unary(&mut self) -> Option<f64> {
        // Every recursive path goes through here.
        if self.depth == MAX_DEPTH {
            return None;
        }
        self.depth += 1;
        let value = match self.peek() {
            Some('-' | '−') => {
                self.pos += 1;
                self.unary().map(|v| -v)
            }
            Some('+') => {
                self.pos += 1;
                self.unary()
            }
            _ => self.power(),
        };
        self.depth -= 1;
        value
    }

    fn power(&mut self) -> Option<f64> {
        let base = self.atom()?;
        if self.peek() != Some('^') {
            return Some(base);
        }
        self.pos += 1;
        self.operators += 1;
        Some(base.powf(self.unary()?))
    }

    /// The square root of the atom that follows. Counts as an operator, so
    /// that "√9" alone is a calculation.
    fn root(&mut self) -> Option<f64> {
        // "√√√…" recurses without passing through `unary`.
        if self.depth == MAX_DEPTH {
            return None;
        }
        self.depth += 1;
        self.operators += 1;
        let value = self.atom().map(f64::sqrt);
        self.depth -= 1;
        value
    }

    fn atom(&mut self) -> Option<f64> {
        if self.peek()? == '√' {
            self.pos += 1;
            return self.root();
        }
        if self.chars[self.pos..].starts_with(&['s', 'q', 'r', 't', '(']) {
            self.pos += 4;
            return self.root();
        }
        if self.peek()? == '(' {
            self.pos += 1;
            let value = self.sum()?;
            if self.peek()? != ')' {
                return None;
            }
            self.pos += 1;
            return Some(value);
        }
        let start = self.pos;
        while self.peek().is_some_and(is_number_char) {
            self.pos += 1;
        }
        self.chars[start..self.pos].iter().collect::<String>().parse().ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn calc(input: &str) -> Option<String> {
        evaluate(input).map(format)
    }

    #[test]
    fn evaluates_with_precedence() {
        for (input, expected) in [
            ("120 / 4", "30"),
            ("2 + 3 * 4", "14"),
            ("(2 + 3) * 4", "20"),
            ("10 - 4 - 3", "3"),
            ("2 ^ 3 ^ 2", "512"),
            ("-2 ^ 2", "-4"),
            ("2 ^ -1", "0.5"),
            ("6 × 7 ÷ 2", "21"),
            ("0.1 + 0.2", "0.3"),
            ("123456789012 * 10", "1234567890120"),
            (".5 * 4", "2"),
            ("1 - 1", "0"),
            ("sqrt(9)", "3"),
            ("Sqrt (2 + 2) * 3", "6"),
            ("√16 + 1", "5"),
            ("√(9) ^ 2", "9"),
            ("√√16", "2"),
            ("-√4", "-2"),
            ("sqrt(2)", "1.4142135623731"),
        ] {
            assert_eq!(calc(input).as_deref(), Some(expected), "{input}");
        }
    }

    #[test]
    fn rejects_everything_else() {
        for input in [
            "", "42", "-5", "(5)", "1 +", "* 2", "1 / 0", "1 2 + 3", "1..2 + 1", "(1 + 2",
            "1 + 2)", "safari", "main.rs", "1password", "c++", "sqrt", "sqrt 9", "sqrt()", "sqrt(9", "√", "√-4", "sqrt(-4)",
        ] {
            assert_eq!(calc(input), None, "{input}");
        }
    }

    #[test]
    fn survives_deep_nesting() {
        assert_eq!(evaluate(&"(".repeat(100_000)), None);
        assert_eq!(evaluate(&"√".repeat(100_000)), None);
        assert_eq!(evaluate(&format!("1{}1", "-".repeat(100_000))), None);
    }
}
