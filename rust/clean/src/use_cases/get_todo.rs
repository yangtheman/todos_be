use super::{TodoOutput, TodoRepository, UseCaseError};
use std::sync::Arc;

pub struct GetTodo {
    repo: Arc<dyn TodoRepository>,
}

impl GetTodo {
    pub fn new(repo: Arc<dyn TodoRepository>) -> Self {
        Self { repo }
    }

    pub fn execute(&self, id: u64) -> Result<TodoOutput, UseCaseError> {
        self.repo
            .find_by_id(id)?
            .map(TodoOutput::from)
            .ok_or(UseCaseError::NotFound)
    }
}
