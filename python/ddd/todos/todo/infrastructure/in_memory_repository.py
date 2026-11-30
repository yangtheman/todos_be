"""Infrastructure: in-memory TodoRepository implementation."""

import copy
import threading

from todos.todo.domain.todo import Todo
from todos.todo.domain.values import TodoId


class InMemoryTodoRepository:
    """Thread-safe dict store. Keeps and returns copies so no two requests share one aggregate instance."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._todos: dict[TodoId, Todo] = {}
        self._last_id = 0

    def next_id(self) -> TodoId:
        with self._lock:
            self._last_id += 1
            return TodoId(self._last_id)

    def find_by_id(self, todo_id: TodoId) -> Todo | None:
        with self._lock:
            todo = self._todos.get(todo_id)
            return copy.deepcopy(todo) if todo else None

    def find_all(self) -> list[Todo]:
        with self._lock:
            return [copy.deepcopy(t) for t in self._todos.values()]

    def save(self, todo: Todo) -> None:
        with self._lock:
            self._todos[todo.id] = copy.deepcopy(todo)

    def delete(self, todo_id: TodoId) -> None:
        with self._lock:
            self._todos.pop(todo_id, None)
