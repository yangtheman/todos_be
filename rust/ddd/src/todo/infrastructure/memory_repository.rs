//! In-memory implementation of the domain's `TodoRepository`.

use crate::todo::domain::{RepositoryError, Todo, TodoId, TodoRepository};
use std::collections::BTreeMap;
use std::sync::RwLock;

#[derive(Default)]
pub struct InMemoryTodoRepository {
    state: RwLock<State>,
}

#[derive(Default)]
struct State {
    last_id: u64,
    // BTreeMap keeps entries ordered by id, which `find_all` relies on.
    todos: BTreeMap<TodoId, Todo>,
}

// A map cannot fail, so every method returns `Ok`.
impl TodoRepository for InMemoryTodoRepository {
    fn next_id(&self) -> Result<TodoId, RepositoryError> {
        let mut state = self.state.write().unwrap();
        state.last_id += 1;
        Ok(TodoId::new(state.last_id))
    }

    fn find_by_id(&self, id: TodoId) -> Result<Option<Todo>, RepositoryError> {
        Ok(self.state.read().unwrap().todos.get(&id).cloned())
    }

    fn find_all(&self) -> Result<Vec<Todo>, RepositoryError> {
        Ok(self.state.read().unwrap().todos.values().cloned().collect())
    }

    fn save(&self, todo: &Todo) -> Result<(), RepositoryError> {
        self.state.write().unwrap().todos.insert(todo.id(), todo.clone());
        Ok(())
    }

    fn delete(&self, id: TodoId) -> Result<(), RepositoryError> {
        self.state.write().unwrap().todos.remove(&id);
        Ok(())
    }
}
