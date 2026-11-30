//! Domain errors.

use super::repository::RepositoryError;
use super::values::{Description, Title, TodoId};
use std::fmt;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TodoError {
    BlankTitle,
    TitleTooLong,
    DescriptionTooLong,
    NotFound(TodoId),
    Repository(RepositoryError),
}

impl fmt::Display for TodoError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::BlankTitle => write!(f, "title must not be blank"),
            Self::TitleTooLong => write!(f, "title must be at most {} characters", Title::MAX_CHARS),
            Self::DescriptionTooLong => write!(
                f,
                "description must be at most {} characters",
                Description::MAX_CHARS
            ),
            Self::NotFound(id) => write!(f, "todo {id} not found"),
            Self::Repository(e) => e.fmt(f),
        }
    }
}

impl From<RepositoryError> for TodoError {
    fn from(e: RepositoryError) -> Self {
        Self::Repository(e)
    }
}
