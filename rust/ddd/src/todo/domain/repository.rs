//! Repository interface. Lives in the domain; works in whole aggregates.

use super::todo::Todo;
use super::values::TodoId;
use std::fmt;

/// Every method returns `Result` because a real store can fail (disk, network).
/// `RepositoryError` carries only a message, so no database type enters the domain.
pub trait TodoRepository: Send + Sync {
    /// Allocates an id that has never been handed out before, even across restarts.
    fn next_id(&self) -> Result<TodoId, RepositoryError>;
    fn find_by_id(&self, id: TodoId) -> Result<Option<Todo>, RepositoryError>;
    /// All todos, ordered by id.
    fn find_all(&self) -> Result<Vec<Todo>, RepositoryError>;
    fn save(&self, todo: &Todo) -> Result<(), RepositoryError>;
    fn delete(&self, id: TodoId) -> Result<(), RepositoryError>;
}

/// The store could not complete the operation.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RepositoryError(pub String);

impl fmt::Display for RepositoryError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "storage error: {}", self.0)
    }
}
