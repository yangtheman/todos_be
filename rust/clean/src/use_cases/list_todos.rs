use super::{TodoOutput, TodoRepository, UseCaseError};
use std::sync::Arc;

pub struct ListTodos {
    repo: Arc<dyn TodoRepository>,
}

impl ListTodos {
    pub fn new(repo: Arc<dyn TodoRepository>) -> Self {
        Self { repo }
    }

    pub fn execute(&self) -> Result<Vec<TodoOutput>, UseCaseError> {
        let mut todos = self.repo.find_all()?;
        todos.sort_by_key(|t| t.id);
        Ok(todos.into_iter().map(TodoOutput::from).collect())
    }
}
