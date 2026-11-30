"""Composition root: builds the infrastructure, injects it into the application service, starts the server."""

import logging
import os
import sys
from http.server import ThreadingHTTPServer

from todos.todo.application.service import TodoApplicationService
from todos.todo.domain.repository import TodoRepository
from todos.todo.infrastructure.http_api import make_handler
from todos.todo.infrastructure.in_memory_repository import InMemoryTodoRepository
from todos.todo.infrastructure.logging_event_publisher import LoggingEventPublisher
from todos.todo.infrastructure.sqlite_repository import SqliteTodoRepository

DEFAULT_PORT = 8702
DEFAULT_REDIS_PREFIX = "todos:python:ddd:"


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
            from todos.todo.infrastructure.redis_repository import RedisTodoRepository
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
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(name)s %(message)s")
    repo = build_repository()
    service = TodoApplicationService(repo, LoggingEventPublisher())
    port = int(os.environ.get("PORT", DEFAULT_PORT))
    server = ThreadingHTTPServer(("127.0.0.1", port), make_handler(service))
    print(f"ddd todos listening on http://127.0.0.1:{port} (storage: {type(repo).__name__})", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
