//! Entities layer: the Todo record and its business rules. No HTTP, JSON, or storage.

use chrono::{DateTime, Utc};
use std::fmt;

pub const MAX_TITLE_CHARS: usize = 200;
pub const MAX_DESCRIPTION_CHARS: usize = 2000;

#[derive(Debug, Clone, PartialEq)]
pub struct Todo {
    pub id: u64,
    pub title: String,
    pub description: String,
    pub completed: bool,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ValidationError {
    BlankTitle,
    TitleTooLong,
    DescriptionTooLong,
}

impl fmt::Display for ValidationError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::BlankTitle => write!(f, "title must not be blank"),
            Self::TitleTooLong => write!(f, "title must be at most {MAX_TITLE_CHARS} characters"),
            Self::DescriptionTooLong => {
                write!(f, "description must be at most {MAX_DESCRIPTION_CHARS} characters")
            }
        }
    }
}

impl Todo {
    /// Builds an open todo. `title` and `description` must already have passed
    /// `normalize_title` and `validate_description`.
    pub fn new(id: u64, title: String, description: String, now: DateTime<Utc>) -> Self {
        Self {
            id,
            title,
            description,
            completed: false,
            created_at: now,
            updated_at: now,
        }
    }
}

/// Trims the title and checks it is 1..=200 characters.
pub fn normalize_title(raw: &str) -> Result<String, ValidationError> {
    let title = raw.trim();
    match title.chars().count() {
        0 => Err(ValidationError::BlankTitle),
        n if n > MAX_TITLE_CHARS => Err(ValidationError::TitleTooLong),
        _ => Ok(title.to_string()),
    }
}

pub fn validate_description(raw: &str) -> Result<String, ValidationError> {
    if raw.chars().count() > MAX_DESCRIPTION_CHARS {
        return Err(ValidationError::DescriptionTooLong);
    }
    Ok(raw.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn new_todo_starts_open() {
        let todo = Todo::new(1, "Buy milk".into(), String::new(), Utc::now());
        assert!(!todo.completed);
        assert_eq!(todo.created_at, todo.updated_at);
    }

    #[test]
    fn title_rules() {
        assert_eq!(normalize_title("  Buy milk "), Ok("Buy milk".to_string()));
        assert_eq!(normalize_title("   "), Err(ValidationError::BlankTitle));
        assert!(normalize_title(&"a".repeat(200)).is_ok());
        assert_eq!(normalize_title(&"a".repeat(201)), Err(ValidationError::TitleTooLong));
        // Length counts characters, not bytes.
        assert!(normalize_title(&"é".repeat(200)).is_ok());
    }

    #[test]
    fn description_rules() {
        assert!(validate_description(&"a".repeat(2000)).is_ok());
        assert_eq!(
            validate_description(&"a".repeat(2001)),
            Err(ValidationError::DescriptionTooLong)
        );
    }
}
