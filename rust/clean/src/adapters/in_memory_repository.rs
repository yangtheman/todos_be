//! Interface adapter: implements the `TodoRepository` port over an in-memory map.

use crate::entities::Todo;
use crate::use_cases::{RepositoryError, TodoRepository};
use std::collections::BTreeMap;
use std::sync::RwLock;

#[derive(Default)]
pub struct InMemoryTodoRepository {
    state: RwLock<State>,
}

#[derive(Default)]
struct State {
    last_id: u64,
    todos: BTreeMap<u64, Todo>,
}

// A map cannot fail, so every method returns `Ok`.
impl TodoRepository for InMemoryTodoRepository {
    fn next_id(&self) -> Result<u64, RepositoryError> {
        let mut state = self.state.write().unwrap();
        state.last_id += 1;
        Ok(state.last_id)
    }

    fn find_all(&self) -> Result<Vec<Todo>, RepositoryError> {
        Ok(self.state.read().unwrap().todos.values().cloned().collect())
    }

    fn find_by_id(&self, id: u64) -> Result<Option<Todo>, RepositoryError> {
        Ok(self.state.read().unwrap().todos.get(&id).cloned())
    }

    fn save(&self, todo: Todo) -> Result<(), RepositoryError> {
        self.state.write().unwrap().todos.insert(todo.id, todo);
        Ok(())
    }

    fn delete(&self, id: u64) -> Result<bool, RepositoryError> {
        Ok(self.state.write().unwrap().todos.remove(&id).is_some())
    }
}
