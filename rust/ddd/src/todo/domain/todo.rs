//! `Todo` aggregate root. Fields are private; state changes only through the
//! behavior methods below, each of which records a domain event.

use super::events::TodoEvent;
use super::values::{Description, Title, TodoId};
use chrono::{DateTime, Utc};

#[derive(Debug, Clone)]
pub struct Todo {
    id: TodoId,
    title: Title,
    description: Description,
    completed: bool,
    created_at: DateTime<Utc>,
    updated_at: DateTime<Utc>,
    events: Vec<TodoEvent>,
}

impl Todo {
    pub fn create(id: TodoId, title: Title, description: Description, now: DateTime<Utc>) -> Self {
        Self {
            id,
            events: vec![TodoEvent::TodoCreated { id, title: title.clone() }],
            title,
            description,
            completed: false,
            created_at: now,
            updated_at: now,
        }
    }

    /// Rebuilds a stored aggregate as it was saved. Records no event, because
    /// nothing happened; only repositories should call this.
    pub fn reconstitute(
        id: TodoId,
        title: Title,
        description: Description,
        completed: bool,
        created_at: DateTime<Utc>,
        updated_at: DateTime<Utc>,
    ) -> Self {
        Self {
            id,
            title,
            description,
            completed,
            created_at,
            updated_at,
            events: Vec::new(),
        }
    }

    pub fn rename(&mut self, title: Title, now: DateTime<Utc>) {
        if title == self.title {
            return;
        }
        self.events.push(TodoEvent::TodoRenamed { id: self.id, title: title.clone() });
        self.title = title;
        self.updated_at = now;
    }

    /// ARCHITECTURE.md defines no event for description changes, so none is recorded.
    pub fn change_description(&mut self, description: Description, now: DateTime<Utc>) {
        if description == self.description {
            return;
        }
        self.description = description;
        self.updated_at = now;
    }

    pub fn complete(&mut self, now: DateTime<Utc>) {
        if self.completed {
            return;
        }
        self.completed = true;
        self.updated_at = now;
        self.events.push(TodoEvent::TodoCompleted { id: self.id });
    }

    pub fn reopen(&mut self, now: DateTime<Utc>) {
        if !self.completed {
            return;
        }
        self.completed = false;
        self.updated_at = now;
        self.events.push(TodoEvent::TodoReopened { id: self.id });
    }

    /// Records the deletion; the repository removes the aggregate.
    pub fn delete(&mut self) {
        self.events.push(TodoEvent::TodoDeleted { id: self.id });
    }

    /// Hands recorded events to the caller and clears them.
    pub fn take_events(&mut self) -> Vec<TodoEvent> {
        std::mem::take(&mut self.events)
    }

    pub fn id(&self) -> TodoId {
        self.id
    }
    pub fn title(&self) -> &Title {
        &self.title
    }
    pub fn description(&self) -> &Description {
        &self.description
    }
    pub fn is_completed(&self) -> bool {
        self.completed
    }
    pub fn created_at(&self) -> DateTime<Utc> {
        self.created_at
    }
    pub fn updated_at(&self) -> DateTime<Utc> {
        self.updated_at
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn new_todo() -> Todo {
        let mut todo = Todo::create(
            TodoId::new(1),
            Title::new("Buy milk").unwrap(),
            Description::default(),
            Utc::now(),
        );
        todo.take_events();
        todo
    }

    #[test]
    fn create_records_event_and_starts_open() {
        let mut todo = Todo::create(
            TodoId::new(1),
            Title::new("Buy milk").unwrap(),
            Description::default(),
            Utc::now(),
        );
        assert!(!todo.is_completed());
        assert!(matches!(todo.take_events()[..], [TodoEvent::TodoCreated { .. }]));
        assert!(todo.take_events().is_empty());
    }

    #[test]
    fn complete_then_reopen_records_events() {
        let mut todo = new_todo();
        todo.complete(Utc::now());
        assert!(todo.is_completed());
        todo.reopen(Utc::now());
        assert!(!todo.is_completed());
        let id = TodoId::new(1);
        assert_eq!(
            todo.take_events(),
            vec![TodoEvent::TodoCompleted { id }, TodoEvent::TodoReopened { id }]
        );
    }

    #[test]
    fn completing_twice_records_one_event() {
        let mut todo = new_todo();
        todo.complete(Utc::now());
        todo.complete(Utc::now());
        assert_eq!(todo.take_events().len(), 1);
    }

    #[test]
    fn rename_to_same_title_is_a_no_op() {
        let mut todo = new_todo();
        todo.rename(Title::new("Buy milk").unwrap(), Utc::now());
        assert!(todo.take_events().is_empty());
    }
}
