"""Interface adapter: presenter that turns a use-case output DTO into a JSON-ready dict."""

from datetime import UTC, datetime
from typing import Any

from todos.use_cases.dto import TodoOutput


def _rfc3339(dt: datetime) -> str:
    return dt.astimezone(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def present_todo(todo: TodoOutput) -> dict[str, Any]:
    return {
        "id": todo.id,
        "title": todo.title,
        "description": todo.description,
        "completed": todo.completed,
        "created_at": _rfc3339(todo.created_at),
        "updated_at": _rfc3339(todo.updated_at),
    }
