//! Use cases layer: one module per operation, plus the port and DTOs they share.
//! Depends only on `entities`.

mod create_todo;
mod delete_todo;
mod get_todo;
mod list_todos;
mod update_todo;

pub use create_todo::{CreateTodo, CreateTodoInput};
pub use delete_todo::DeleteTodo;
pub use get_todo::GetTodo;
pub use list_todos::ListTodos;
pub use update_todo::{UpdateTodo, UpdateTodoInput};

use crate::entities::{Todo, ValidationError};
use chrono::{DateTime, Utc};
use std::fmt;

/// Port owned by the use cases. Adapters implement it.
///
/// Every method returns `Result` because a real store can fail (disk, network).
/// The error carries only a message, so no database type leaks inward.
pub trait TodoRepository: Send + Sync {
    /// Allocates an id that has never been handed out before, even across restarts.
    fn next_id(&self) -> Result<u64, RepositoryError>;
    fn find_all(&self) -> Result<Vec<Todo>, RepositoryError>;
    fn find_by_id(&self, id: u64) -> Result<Option<Todo>, RepositoryError>;
    fn save(&self, todo: Todo) -> Result<(), RepositoryError>;
    /// Returns false if no todo had that id.
    fn delete(&self, id: u64) -> Result<bool, RepositoryError>;
}

/// The store could not complete the operation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RepositoryError(pub String);

impl fmt::Display for RepositoryError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "storage error: {}", self.0)
    }
}

#[derive(Debug, PartialEq)]
pub enum UseCaseError {
    Invalid(ValidationError),
    NotFound,
    Repository(RepositoryError),
}

impl From<ValidationError> for UseCaseError {
    fn from(e: ValidationError) -> Self {
        Self::Invalid(e)
    }
}

impl From<RepositoryError> for UseCaseError {
    fn from(e: RepositoryError) -> Self {
        Self::Repository(e)
    }
}

/// Output DTO returned by every use case that yields a todo.
#[derive(Debug, Clone, PartialEq)]
pub struct TodoOutput {
    pub id: u64,
    pub title: String,
    pub description: String,
    pub completed: bool,
    pub created_at: DateTime<Utc>,
    pub updated_at: DateTime<Utc>,
}

impl From<Todo> for TodoOutput {
    fn from(t: Todo) -> Self {
        Self {
            id: t.id,
            title: t.title,
            description: t.description,
            completed: t.completed,
            created_at: t.created_at,
            updated_at: t.updated_at,
        }
    }
}
