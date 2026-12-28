//! The code the support agent tells the other person.

use hbb_common::rand::{rngs::OsRng, Rng};

const CODE_LEN: usize = 9;
/// These leading digits only select the relay slot, so the relay server gets to know them. The
/// remaining ones stay secret: a stranger who tries to join has one guess in 100,000 per code.
const SLOT_LEN: usize = 4;
const SLOT_PREFIX: &str = "ebizsupport-";

/// A valid one-time code.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Code(String);

impl Code {
    pub fn generate() -> Self {
        Self(
            (0..CODE_LEN)
                .map(|_| char::from(b'0' + OsRng.gen_range(0..10u8)))
                .collect(),
        )
    }

    /// Accepts what a person types: blanks and dashes between the digits are ignored.
    pub fn parse(input: &str) -> Option<Self> {
        let digits: String = input
            .chars()
            .filter(|c| !c.is_whitespace() && *c != '-')
            .collect();
        (digits.len() == CODE_LEN && digits.bytes().all(|b| b.is_ascii_digit()))
            .then_some(Self(digits))
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }

    pub fn slot(&self) -> String {
        format!("{SLOT_PREFIX}{}", &self.0[..SLOT_LEN])
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generated_codes_are_valid_and_differ() {
        let codes: Vec<_> = (0..20).map(|_| Code::generate()).collect();
        for code in &codes {
            assert_eq!(Code::parse(code.as_str()).as_ref(), Some(code));
        }
        assert!(codes.iter().any(|code| code != &codes[0]));
    }

    #[test]
    fn parse_ignores_separators() {
        assert_eq!(Code::parse(" 482 715-306 ").unwrap().as_str(), "482715306");
    }

    #[test]
    fn parse_rejects_anything_but_nine_digits() {
        for input in ["", "48271530", "4827153061", "48271530a", "４８２715306"] {
            assert_eq!(Code::parse(input), None, "{input}");
        }
    }

    #[test]
    fn slot_reveals_only_the_leading_digits() {
        let slot = Code::parse("482715306").unwrap().slot();
        assert_eq!(slot, "ebizsupport-4827");
        assert!(crate::common::check_relay_uuid(&slot).is_ok());
    }
}
