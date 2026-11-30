//! Domain events: facts the aggregate records when its behavior runs.

use super::values::{Title, TodoId};

// Variant names match the event names in ARCHITECTURE.md.
#[allow(clippy::enum_variant_names)]
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum TodoEvent {
    TodoCreated { id: TodoId, title: Title },
    TodoRenamed { id: TodoId, title: Title },
    TodoCompleted { id: TodoId },
    TodoReopened { id: TodoId },
    TodoDeleted { id: TodoId },
}
