"""Use-case layer: plain input/output DTOs and the not-found error."""

from dataclasses import dataclass
from datetime import datetime

from todos.entities.todo import Todo


class TodoNotFound(Exception):
    def __init__(self, id: int) -> None:
        super().__init__(f"todo {id} not found")


@dataclass(frozen=True)
class TodoIdInput:
    id: int


@dataclass(frozen=True)
class CreateTodoInput:
    title: str
    description: str = ""


@dataclass(frozen=True)
class UpdateTodoInput:
    id: int
    title: str | None = None
    description: str | None = None
    completed: bool | None = None


@dataclass(frozen=True)
class TodoOutput:
    id: int
    title: str
    description: str
    completed: bool
    created_at: datetime
    updated_at: datetime

    @classmethod
    def from_entity(cls, todo: Todo) -> "TodoOutput":
        return cls(todo.id, todo.title, todo.description, todo.completed, todo.created_at, todo.updated_at)
