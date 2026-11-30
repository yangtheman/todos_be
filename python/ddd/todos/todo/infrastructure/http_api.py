"""Infrastructure: HTTP interface. Translates requests into application-service calls and aggregates into JSON."""

import json
import logging
import re
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler
from typing import Any
from urllib.parse import urlsplit

from todos.todo.application.service import EditTodo, TodoApplicationService
from todos.todo.domain.errors import InvalidValue, TodoNotFound
from todos.todo.domain.todo import Todo

_ITEM_PATH = re.compile(r"/todos/([^/]+)")
_POSITIVE_INT = re.compile(r"[0-9]+")
_JSON_TYPE: dict[type, str] = {str: "string", bool: "boolean"}

log = logging.getLogger(__name__)


class HttpError(Exception):
    def __init__(self, status: HTTPStatus, message: str) -> None:
        super().__init__(message)
        self.status = status
        self.message = message


def make_handler(service: TodoApplicationService) -> type[BaseHTTPRequestHandler]:
    """http.server builds a new handler per request, so the service is bound through a closure."""

    class TodoHandler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            self._dispatch("GET")

        def do_POST(self) -> None:
            self._dispatch("POST")

        def do_PATCH(self) -> None:
            self._dispatch("PATCH")

        def do_DELETE(self) -> None:
            self._dispatch("DELETE")

        def _dispatch(self, method: str) -> None:
            try:
                status, body = self._route(method)
            except HttpError as e:
                status, body = e.status, {"error": e.message}
            except InvalidValue as e:
                status, body = HTTPStatus.BAD_REQUEST, {"error": str(e)}
            except TodoNotFound as e:
                status, body = HTTPStatus.NOT_FOUND, {"error": str(e)}
            except Exception:
                # Storage I/O failures (SQLite, Redis) surface here as exceptions.
                log.exception("%s %s failed", method, self.path)
                status, body = HTTPStatus.INTERNAL_SERVER_ERROR, {"error": "internal error"}
            self._send(status, body)

        def _route(self, method: str) -> tuple[HTTPStatus, Any]:
            path = urlsplit(self.path).path
            if path == "/todos":
                if method == "GET":
                    return HTTPStatus.OK, [_to_json(t) for t in service.list_todos()]
                if method == "POST":
                    data = self._read_json_object()
                    title = _field(data, "title", str)
                    if title is None:
                        raise HttpError(HTTPStatus.BAD_REQUEST, "title is required")
                    description = _field(data, "description", str) or ""
                    return HTTPStatus.CREATED, _to_json(service.create_todo(title, description))
                raise HttpError(HTTPStatus.METHOD_NOT_ALLOWED, "method not allowed")

            match = _ITEM_PATH.fullmatch(path)
            if match is None:
                raise HttpError(HTTPStatus.NOT_FOUND, "not found")
            if not _POSITIVE_INT.fullmatch(match.group(1)) or int(match.group(1)) < 1:
                raise HttpError(HTTPStatus.BAD_REQUEST, "id must be a positive integer")
            todo_id = int(match.group(1))

            if method == "GET":
                return HTTPStatus.OK, _to_json(service.get_todo(todo_id))
            if method == "PATCH":
                data = self._read_json_object()
                cmd = EditTodo(
                    todo_id=todo_id,
                    title=_field(data, "title", str),
                    description=_field(data, "description", str),
                    completed=_field(data, "completed", bool),
                )
                return HTTPStatus.OK, _to_json(service.edit_todo(cmd))
            if method == "DELETE":
                service.delete_todo(todo_id)
                return HTTPStatus.NO_CONTENT, None
            raise HttpError(HTTPStatus.METHOD_NOT_ALLOWED, "method not allowed")

        def _read_json_object(self) -> dict[str, Any]:
            try:
                length = int(self.headers.get("Content-Length") or 0)
                data = json.loads(self.rfile.read(length))
            except (ValueError, UnicodeDecodeError):  # JSONDecodeError is a ValueError
                raise HttpError(HTTPStatus.BAD_REQUEST, "malformed JSON") from None
            if not isinstance(data, dict):
                raise HttpError(HTTPStatus.BAD_REQUEST, "body must be a JSON object")
            return data

        def _send(self, status: HTTPStatus, body: Any) -> None:
            self.send_response(status)
            if body is None:
                self.end_headers()
                return
            payload = json.dumps(body).encode()
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)

    return TodoHandler


def _field[T](data: dict[str, Any], name: str, kind: type[T]) -> T | None:
    """Return data[name] if present, None if absent; 400 if present with the wrong JSON type."""
    if name not in data:
        return None
    value = data[name]
    if not isinstance(value, kind):
        raise HttpError(HTTPStatus.BAD_REQUEST, f"{name} must be a {_JSON_TYPE[kind]}")
    return value


def _to_json(todo: Todo) -> dict[str, Any]:
    return {
        "id": todo.id.value,
        "title": todo.title.value,
        "description": todo.description.value,
        "completed": todo.completed,
        "created_at": todo.created_at.strftime("%Y-%m-%dT%H:%M:%SZ"),
        "updated_at": todo.updated_at.strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
