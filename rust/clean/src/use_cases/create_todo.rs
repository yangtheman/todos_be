use super::{TodoOutput, TodoRepository, UseCaseError};
use crate::entities::{Todo, normalize_title, validate_description};
use chrono::Utc;
use std::sync::Arc;

pub struct CreateTodoInput {
    pub title: String,
    pub description: Option<String>,
}

pub struct CreateTodo {
    repo: Arc<dyn TodoRepository>,
}

impl CreateTodo {
    pub fn new(repo: Arc<dyn TodoRepository>) -> Self {
        Self { repo }
    }

    pub fn execute(&self, input: CreateTodoInput) -> Result<TodoOutput, UseCaseError> {
        // Validate before taking an id so rejected requests do not consume one.
        let title = normalize_title(&input.title)?;
        let description = validate_description(&input.description.unwrap_or_default())?;
        let todo = Todo::new(self.repo.next_id()?, title, description, Utc::now());
        self.repo.save(todo.clone())?;
        Ok(todo.into())
    }
}
