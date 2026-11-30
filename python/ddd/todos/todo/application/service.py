"""Application service: loads aggregates, calls domain behavior, saves, then publishes events."""

import threading
from dataclasses import dataclass
from datetime import UTC, datetime
from typing import Protocol

from todos.todo.domain.errors import TodoNotFound
from todos.todo.domain.events import DomainEvent
from todos.todo.domain.repository import TodoRepository
from todos.todo.domain.todo import Todo
from todos.todo.domain.values import Description, Title, TodoId


class EventPublisher(Protocol):
    def publish(self, events: list[DomainEvent]) -> None: ...


@dataclass(frozen=True)
class EditTodo:
    """Command for PATCH. None means the field was not sent."""

    todo_id: int
    title: str | None = None
    description: str | None = None
    completed: bool | None = None


class TodoApplicationService:
    def __init__(self, repo: TodoRepository, publisher: EventPublisher) -> None:
        self._repo = repo
        self._publisher = publisher
        # Each command is one load-change-save unit. The lock keeps concurrent
        # commands from interleaving (e.g. a PATCH re-saving a todo a DELETE just removed).
        self._lock = threading.Lock()

    def list_todos(self) -> list[Todo]:
        return sorted(self._repo.find_all(), key=lambda t: t.id.value)

    def get_todo(self, todo_id: int) -> Todo:
        return self._load(todo_id)

    def create_todo(self, title: str, description: str) -> Todo:
        # Build value objects first so invalid input does not consume an id.
        valid_title, valid_description = Title(title), Description(description)
        with self._lock:
            todo = Todo.create(self._repo.next_id(), valid_title, valid_description, _now())
            self._commit(todo)
        return todo

    def edit_todo(self, cmd: EditTodo) -> Todo:
        # Validate every field before touching the aggregate, so a bad field changes nothing.
        title = Title(cmd.title) if cmd.title is not None else None
        description = Description(cmd.description) if cmd.description is not None else None
        with self._lock:
            todo = self._load(cmd.todo_id)
            now = _now()
            if title is not None:
                todo.rename(title, now)
            if description is not None:
                todo.change_description(description, now)
            if cmd.completed is True:
                todo.complete(now)
            elif cmd.completed is False:
                todo.reopen(now)
            self._commit(todo)
        return todo

    def delete_todo(self, todo_id: int) -> None:
        with self._lock:
            todo = self._load(todo_id)
            todo.delete(_now())
            events = todo.pull_events()
            self._repo.delete(todo.id)
            self._publisher.publish(events)

    def _load(self, todo_id: int) -> Todo:
        # A non-positive id cannot name a todo, so it is "not found" rather than invalid input.
        todo = self._repo.find_by_id(TodoId(todo_id)) if todo_id > 0 else None
        if todo is None:
            raise TodoNotFound(todo_id)
        return todo

    def _commit(self, todo: Todo) -> None:
        # Pull events before saving so the stored copy carries none; publish only after the save succeeds.
        events = todo.pull_events()
        self._repo.save(todo)
        self._publisher.publish(events)


def _now() -> datetime:
    return datetime.now(UTC)
