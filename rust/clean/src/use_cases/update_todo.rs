use super::{TodoOutput, TodoRepository, UseCaseError};
use crate::entities::{normalize_title, validate_description};
use chrono::Utc;
use std::sync::Arc;

/// Partial patch: `None` means "leave unchanged".
#[derive(Default)]
pub struct UpdateTodoInput {
    pub title: Option<String>,
    pub description: Option<String>,
    pub completed: Option<bool>,
}

pub struct UpdateTodo {
    repo: Arc<dyn TodoRepository>,
}

impl UpdateTodo {
    pub fn new(repo: Arc<dyn TodoRepository>) -> Self {
        Self { repo }
    }

    pub fn execute(&self, id: u64, input: UpdateTodoInput) -> Result<TodoOutput, UseCaseError> {
        let mut todo = self.repo.find_by_id(id)?.ok_or(UseCaseError::NotFound)?;
        if let Some(title) = input.title {
            todo.title = normalize_title(&title)?;
        }
        if let Some(description) = input.description {
            todo.description = validate_description(&description)?;
        }
        if let Some(completed) = input.completed {
            todo.completed = completed;
        }
        todo.updated_at = Utc::now();
        self.repo.save(todo.clone())?;
        Ok(todo.into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::entities::{Todo, ValidationError};
    use crate::use_cases::RepositoryError;
    use std::collections::BTreeMap;
    use std::sync::Mutex;

    /// Test double for the port, so the use case is tested without any adapter.
    #[derive(Default)]
    struct FakeRepo(Mutex<BTreeMap<u64, Todo>>);

    impl TodoRepository for FakeRepo {
        fn next_id(&self) -> Result<u64, RepositoryError> {
            unimplemented!()
        }
        fn find_all(&self) -> Result<Vec<Todo>, RepositoryError> {
            Ok(self.0.lock().unwrap().values().cloned().collect())
        }
        fn find_by_id(&self, id: u64) -> Result<Option<Todo>, RepositoryError> {
            Ok(self.0.lock().unwrap().get(&id).cloned())
        }
        fn save(&self, todo: Todo) -> Result<(), RepositoryError> {
            self.0.lock().unwrap().insert(todo.id, todo);
            Ok(())
        }
        fn delete(&self, id: u64) -> Result<bool, RepositoryError> {
            Ok(self.0.lock().unwrap().remove(&id).is_some())
        }
    }

    fn setup() -> (Arc<FakeRepo>, UpdateTodo) {
        let repo = Arc::new(FakeRepo::default());
        let todo = Todo::new(1, "Buy milk".into(), "2% please".into(), Utc::now());
        repo.save(todo).unwrap();
        (repo.clone(), UpdateTodo::new(repo))
    }

    #[test]
    fn applies_only_present_fields() {
        let (repo, update) = setup();
        let out = update
            .execute(1, UpdateTodoInput { completed: Some(true), ..Default::default() })
            .unwrap();
        assert!(out.completed);
        assert_eq!(out.title, "Buy milk");
        assert_eq!(out.description, "2% please");
        assert!(repo.find_by_id(1).unwrap().unwrap().completed);
    }

    #[test]
    fn rejects_blank_title_without_saving() {
        let (repo, update) = setup();
        let err = update
            .execute(
                1,
                UpdateTodoInput {
                    title: Some(" ".into()),
                    completed: Some(true),
                    ..Default::default()
                },
            )
            .unwrap_err();
        assert_eq!(err, UseCaseError::Invalid(ValidationError::BlankTitle));
        assert!(!repo.find_by_id(1).unwrap().unwrap().completed);
    }

    #[test]
    fn missing_todo_is_not_found() {
        let (_, update) = setup();
        let err = update.execute(99, UpdateTodoInput::default()).unwrap_err();
        assert_eq!(err, UseCaseError::NotFound);
    }
}
