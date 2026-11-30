"""Frameworks & drivers: composition root. The only module that knows every concrete type."""

import os
import sys
from http.server import ThreadingHTTPServer

from todos.adapters.http_handler import TodoUseCases, make_handler
from todos.adapters.in_memory_repository import InMemoryTodoRepository
from todos.adapters.sqlite_repository import SqliteTodoRepository
from todos.use_cases.create_todo import CreateTodo
from todos.use_cases.delete_todo import DeleteTodo
from todos.use_cases.get_todo import GetTodo
from todos.use_cases.list_todos import ListTodos
from todos.use_cases.ports import TodoRepository
from todos.use_cases.update_todo import UpdateTodo

DEFAULT_PORT = 8701
DEFAULT_REDIS_PREFIX = "todos:python:clean:"


def build_repository() -> TodoRepository:
    """Pick the TodoRepository implementation from STORAGE. Nothing else knows which one is in use."""
    storage = os.environ.get("STORAGE", "memory")
    if storage == "memory":
        return InMemoryTodoRepository()
    if storage == "sqlite":
        return SqliteTodoRepository(os.environ.get("SQLITE_PATH", "todos.db"))
    if storage == "redis":
        # Imported here so memory and sqlite run without the redis package installed.
        try:
            from todos.adapters.redis_repository import RedisTodoRepository
        except ImportError:
            sys.exit(
                "STORAGE=redis needs the redis package: "
                "python3 -m venv .venv && .venv/bin/pip install -r requirements.txt, then run with .venv/bin/python"
            )
        return RedisTodoRepository(
            os.environ.get("REDIS_URL", "redis://localhost:6380"),
            os.environ.get("REDIS_PREFIX", DEFAULT_REDIS_PREFIX),
        )
    sys.exit(f"unknown STORAGE {storage!r}: use memory, sqlite, or redis")


def main() -> None:
    repo = build_repository()
    use_cases = TodoUseCases(
        list_todos=ListTodos(repo),
        get_todo=GetTodo(repo),
        create_todo=CreateTodo(repo),
        update_todo=UpdateTodo(repo),
        delete_todo=DeleteTodo(repo),
    )
    port = int(os.environ.get("PORT", DEFAULT_PORT))
    server = ThreadingHTTPServer(("127.0.0.1", port), make_handler(use_cases))
    print(f"clean todos listening on http://127.0.0.1:{port} (storage: {type(repo).__name__})", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
