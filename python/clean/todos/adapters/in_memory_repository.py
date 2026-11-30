"""Interface adapter: in-memory implementation of the TodoRepository port."""

import threading
from dataclasses import replace

from todos.entities.todo import Todo


class InMemoryTodoRepository:
    """Thread-safe dict store. Stores and returns copies so callers never share a mutable entity."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._todos: dict[int, Todo] = {}
        self._last_id = 0

    def next_id(self) -> int:
        with self._lock:
            self._last_id += 1
            return self._last_id

    def add(self, todo: Todo) -> None:
        with self._lock:
            self._todos[todo.id] = replace(todo)

    def get(self, id: int) -> Todo | None:
        with self._lock:
            todo = self._todos.get(id)
            return replace(todo) if todo else None

    def list(self) -> list[Todo]:
        with self._lock:
            return [replace(t) for t in self._todos.values()]

    def update(self, todo: Todo) -> bool:
        with self._lock:
            if todo.id not in self._todos:
                return False
            self._todos[todo.id] = replace(todo)
            return True

    def delete(self, id: int) -> bool:
        with self._lock:
            return self._todos.pop(id, None) is not None
