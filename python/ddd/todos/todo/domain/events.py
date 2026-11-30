"""Domain events: facts the Todo aggregate records when its behavior runs."""

from dataclasses import dataclass
from datetime import datetime

from todos.todo.domain.values import Title, TodoId


@dataclass(frozen=True)
class DomainEvent:
    todo_id: TodoId
    occurred_at: datetime


@dataclass(frozen=True)
class TodoCreated(DomainEvent):
    title: Title


@dataclass(frozen=True)
class TodoRenamed(DomainEvent):
    title: Title


@dataclass(frozen=True)
class TodoCompleted(DomainEvent):
    pass


@dataclass(frozen=True)
class TodoReopened(DomainEvent):
    pass


@dataclass(frozen=True)
class TodoDeleted(DomainEvent):
    pass
