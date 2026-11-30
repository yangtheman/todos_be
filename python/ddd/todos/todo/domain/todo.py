"""Aggregate root: Todo. State changes only through its behavior methods, which record domain events."""

from datetime import datetime

from todos.todo.domain.events import (
    DomainEvent,
    TodoCompleted,
    TodoCreated,
    TodoDeleted,
    TodoRenamed,
    TodoReopened,
)
from todos.todo.domain.values import Description, Title, TodoId


class Todo:
    def __init__(
        self,
        todo_id: TodoId,
        title: Title,
        description: Description,
        completed: bool,
        created_at: datetime,
        updated_at: datetime,
    ) -> None:
        self._id = todo_id
        self._title = title
        self._description = description
        self._completed = completed
        self._created_at = created_at
        self._updated_at = updated_at
        self._events: list[DomainEvent] = []

    @classmethod
    def create(cls, todo_id: TodoId, title: Title, description: Description, now: datetime) -> "Todo":
        todo = cls(todo_id, title, description, False, now, now)
        todo._events.append(TodoCreated(todo_id, now, title))
        return todo

    def rename(self, title: Title, now: datetime) -> None:
        if title == self._title:
            return
        self._title = title
        self._touch(now)
        self._events.append(TodoRenamed(self._id, now, title))

    def change_description(self, description: Description, now: datetime) -> None:
        if description == self._description:
            return
        self._description = description
        self._touch(now)

    def complete(self, now: datetime) -> None:
        if self._completed:
            return
        self._completed = True
        self._touch(now)
        self._events.append(TodoCompleted(self._id, now))

    def reopen(self, now: datetime) -> None:
        if not self._completed:
            return
        self._completed = False
        self._touch(now)
        self._events.append(TodoReopened(self._id, now))

    def delete(self, now: datetime) -> None:
        self._events.append(TodoDeleted(self._id, now))

    def pull_events(self) -> list[DomainEvent]:
        """Hand recorded events to the caller and clear them so they are published once."""
        events, self._events = self._events, []
        return events

    def _touch(self, now: datetime) -> None:
        self._updated_at = now

    # Read-only properties: no setters, so callers cannot bypass the behavior methods.
    @property
    def id(self) -> TodoId:
        return self._id

    @property
    def title(self) -> Title:
        return self._title

    @property
    def description(self) -> Description:
        return self._description

    @property
    def completed(self) -> bool:
        return self._completed

    @property
    def created_at(self) -> datetime:
        return self._created_at

    @property
    def updated_at(self) -> datetime:
        return self._updated_at
