//! Value objects. Immutable; each constructor enforces its own rules, so an
//! invalid `Title` or `Description` cannot exist.

use super::errors::TodoError;
use std::fmt;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub struct TodoId(u64);

impl TodoId {
    pub fn new(value: u64) -> Self {
        Self(value)
    }

    pub fn value(self) -> u64 {
        self.0
    }
}

impl fmt::Display for TodoId {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        self.0.fmt(f)
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Title(String);

impl Title {
    pub const MAX_CHARS: usize = 200;

    /// Trims surrounding whitespace, then requires 1..=200 characters.
    pub fn new(raw: &str) -> Result<Self, TodoError> {
        let trimmed = raw.trim();
        match trimmed.chars().count() {
            0 => Err(TodoError::BlankTitle),
            n if n > Self::MAX_CHARS => Err(TodoError::TitleTooLong),
            _ => Ok(Self(trimmed.to_string())),
        }
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct Description(String);

impl Description {
    pub const MAX_CHARS: usize = 2000;

    pub fn new(raw: &str) -> Result<Self, TodoError> {
        if raw.chars().count() > Self::MAX_CHARS {
            return Err(TodoError::DescriptionTooLong);
        }
        Ok(Self(raw.to_string()))
    }

    pub fn as_str(&self) -> &str {
        &self.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn title_is_trimmed() {
        assert_eq!(Title::new("  Buy milk ").unwrap().as_str(), "Buy milk");
    }

    #[test]
    fn title_rejects_blank_and_too_long() {
        assert_eq!(Title::new("   "), Err(TodoError::BlankTitle));
        assert!(Title::new(&"a".repeat(200)).is_ok());
        assert_eq!(Title::new(&"a".repeat(201)), Err(TodoError::TitleTooLong));
    }

    #[test]
    fn description_limit() {
        assert!(Description::new(&"a".repeat(2000)).is_ok());
        assert_eq!(
            Description::new(&"a".repeat(2001)),
            Err(TodoError::DescriptionTooLong)
        );
    }
}
