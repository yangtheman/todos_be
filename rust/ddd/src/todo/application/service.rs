//! `TodoApplicationService`: loads aggregates, calls domain behavior, saves,
//! then publishes the events the aggregate recorded. Holds no business rules.

use crate::todo::domain::{Description, Title, Todo, TodoError, TodoEvent, TodoId, TodoRepository};
use chrono::Utc;
use std::sync::Arc;

/// Outbound port for domain events. Infrastructure provides the implementation.
pub trait EventPublisher: Send + Sync {
    fn publish(&self, events: &[TodoEvent]);
}

pub struct CreateTodo {
    pub title: String,
    pub description: Option<String>,
}

/// Partial update: `None` means "leave unchanged".
#[derive(Default)]
pub struct UpdateTodo {
    pub title: Option<String>,
    pub description: Option<String>,
    pub completed: Option<bool>,
}

pub struct TodoApplicationService {
    repo: Arc<dyn TodoRepository>,
    publisher: Arc<dyn EventPublisher>,
}

impl TodoApplicationService {
    pub fn new(repo: Arc<dyn TodoRepository>, publisher: Arc<dyn EventPublisher>) -> Self {
        Self { repo, publisher }
    }

    pub fn list(&self) -> Result<Vec<Todo>, TodoError> {
        Ok(self.repo.find_all()?)
    }

    pub fn get(&self, id: TodoId) -> Result<Todo, TodoError> {
        self.load(id)
    }

    pub fn create(&self, cmd: CreateTodo) -> Result<Todo, TodoError> {
        // Build value objects first so invalid input never consumes an id.
        let title = Title::new(&cmd.title)?;
        let description = Description::new(cmd.description.as_deref().unwrap_or(""))?;
        let mut todo = Todo::create(self.repo.next_id()?, title, description, Utc::now());
        self.save_and_publish(&mut todo)?;
        Ok(todo)
    }

    /// Translates the patch into domain verbs: rename, change_description, complete, reopen.
    pub fn update(&self, id: TodoId, cmd: UpdateTodo) -> Result<Todo, TodoError> {
        let title = cmd.title.as_deref().map(Title::new).transpose()?;
        let description = cmd.description.as_deref().map(Description::new).transpose()?;
        let mut todo = self.load(id)?;
        let now = Utc::now();
        if let Some(title) = title {
            todo.rename(title, now);
        }
        if let Some(description) = description {
            todo.change_description(description, now);
        }
        match cmd.completed {
            Some(true) => todo.complete(now),
            Some(false) => todo.reopen(now),
            None => {}
        }
        self.save_and_publish(&mut todo)?;
        Ok(todo)
    }

    pub fn delete(&self, id: TodoId) -> Result<(), TodoError> {
        let mut todo = self.load(id)?;
        todo.delete();
        let events = todo.take_events();
        self.repo.delete(id)?;
        self.publisher.publish(&events);
        Ok(())
    }

    fn load(&self, id: TodoId) -> Result<Todo, TodoError> {
        self.repo.find_by_id(id)?.ok_or(TodoError::NotFound(id))
    }

    /// Events are published only after the save succeeds.
    fn save_and_publish(&self, todo: &mut Todo) -> Result<(), TodoError> {
        let events = todo.take_events();
        self.repo.save(todo)?;
        self.publisher.publish(&events);
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::todo::domain::RepositoryError;
    use std::collections::BTreeMap;
    use std::sync::Mutex;

    #[derive(Default)]
    struct FakeRepo {
        last_id: Mutex<u64>,
        todos: Mutex<BTreeMap<TodoId, Todo>>,
    }

    impl TodoRepository for FakeRepo {
        fn next_id(&self) -> Result<TodoId, RepositoryError> {
            let mut id = self.last_id.lock().unwrap();
            *id += 1;
            Ok(TodoId::new(*id))
        }
        fn find_by_id(&self, id: TodoId) -> Result<Option<Todo>, RepositoryError> {
            Ok(self.todos.lock().unwrap().get(&id).cloned())
        }
        fn find_all(&self) -> Result<Vec<Todo>, RepositoryError> {
            Ok(self.todos.lock().unwrap().values().cloned().collect())
        }
        fn save(&self, todo: &Todo) -> Result<(), RepositoryError> {
            self.todos.lock().unwrap().insert(todo.id(), todo.clone());
            Ok(())
        }
        fn delete(&self, id: TodoId) -> Result<(), RepositoryError> {
            self.todos.lock().unwrap().remove(&id);
            Ok(())
        }
    }

    #[derive(Default)]
    struct RecordingPublisher(Mutex<Vec<TodoEvent>>);

    impl EventPublisher for RecordingPublisher {
        fn publish(&self, events: &[TodoEvent]) {
            self.0.lock().unwrap().extend_from_slice(events);
        }
    }

    fn service() -> (TodoApplicationService, Arc<RecordingPublisher>) {
        let publisher = Arc::new(RecordingPublisher::default());
        let svc = TodoApplicationService::new(Arc::new(FakeRepo::default()), publisher.clone());
        (svc, publisher)
    }

    #[test]
    fn completing_a_todo_publishes_todo_completed() {
        let (svc, publisher) = service();
        let todo = svc
            .create(CreateTodo { title: "Buy milk".into(), description: None })
            .unwrap();
        let id = todo.id();

        let updated = svc
            .update(id, UpdateTodo { completed: Some(true), ..Default::default() })
            .unwrap();

        assert!(updated.is_completed());
        assert!(svc.get(id).unwrap().is_completed());
        let events = publisher.0.lock().unwrap();
        assert!(matches!(
            events[..],
            [TodoEvent::TodoCreated { .. }, TodoEvent::TodoCompleted { .. }]
        ));
    }

    #[test]
    fn invalid_title_does_not_consume_an_id() {
        let (svc, _) = service();
        let err = svc.create(CreateTodo { title: " ".into(), description: None });
        assert!(matches!(err, Err(TodoError::BlankTitle)));
        let todo = svc
            .create(CreateTodo { title: "Walk dog".into(), description: None })
            .unwrap();
        assert_eq!(todo.id(), TodoId::new(1));
    }

    #[test]
    fn deleting_a_missing_todo_is_not_found() {
        let (svc, publisher) = service();
        assert_eq!(svc.delete(TodoId::new(9)), Err(TodoError::NotFound(TodoId::new(9))));
        assert!(publisher.0.lock().unwrap().is_empty());
    }
}
