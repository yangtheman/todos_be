use super::{TodoRepository, UseCaseError};
use std::sync::Arc;

pub struct DeleteTodo {
    repo: Arc<dyn TodoRepository>,
}

impl DeleteTodo {
    pub fn new(repo: Arc<dyn TodoRepository>) -> Self {
        Self { repo }
    }

    pub fn execute(&self, id: u64) -> Result<(), UseCaseError> {
        if self.repo.delete(id)? {
            Ok(())
        } else {
            Err(UseCaseError::NotFound)
        }
    }
}
