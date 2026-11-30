"""Infrastructure: Redis TodoRepository implementation (redis-py).

Keys, under a prefix:
  <prefix>next_id    counter, INCR allocates an id
  <prefix>todo:<id>  the aggregate as JSON, same shape as the API resource
  <prefix>ids        sorted set, member and score = id
"""

import json
from datetime import UTC, datetime
from typing import Any

import redis

from todos.todo.domain.todo import Todo
from todos.todo.domain.values import Description, Title, TodoId

_TIME_FORMAT = "%Y-%m-%dT%H:%M:%SZ"


class RedisTodoRepository:
    """redis-py clients hold a connection pool and are safe to share across threads."""

    def __init__(self, url: str, prefix: str) -> None:
        self._r = redis.Redis.from_url(url, decode_responses=True)
        self._r.ping()  # fail at startup, not on the first request
        self._prefix = prefix

    def _key(self, todo_id: TodoId) -> str:
        return f"{self._prefix}todo:{todo_id.value}"

    @property
    def _ids(self) -> str:
        return f"{self._prefix}ids"

    def next_id(self) -> TodoId:
        return TodoId(int(self._r.incr(f"{self._prefix}next_id")))

    def find_by_id(self, todo_id: TodoId) -> Todo | None:
        raw = self._r.get(self._key(todo_id))
        return _from_json(raw) if raw else None

    def find_all(self) -> list[Todo]:
        ids = self._r.zrange(self._ids, 0, -1)
        if not ids:
            return []
        raws = self._r.mget([self._key(TodoId(int(i))) for i in ids])
        return [_from_json(raw) for raw in raws if raw]  # skip one deleted between the two calls

    def save(self, todo: Todo) -> None:
        # pipeline() wraps the commands in MULTI/EXEC, so the JSON and the index change together.
        with self._r.pipeline() as p:
            p.set(self._key(todo.id), _to_json(todo))
            p.zadd(self._ids, {str(todo.id.value): todo.id.value})
            p.execute()

    def delete(self, todo_id: TodoId) -> None:
        with self._r.pipeline() as p:
            p.delete(self._key(todo_id))
            p.zrem(self._ids, str(todo_id.value))
            p.execute()

    def close(self) -> None:
        self._r.close()


def _to_json(todo: Todo) -> str:
    return json.dumps(
        {
            "id": todo.id.value,
            "title": todo.title.value,
            "description": todo.description.value,
            "completed": todo.completed,
            "created_at": todo.created_at.astimezone(UTC).strftime(_TIME_FORMAT),
            "updated_at": todo.updated_at.astimezone(UTC).strftime(_TIME_FORMAT),
        }
    )


def _from_json(raw: str) -> Todo:
    # Rebuild through the constructor, not Todo.create, so loading records no TodoCreated event.
    d: dict[str, Any] = json.loads(raw)
    return Todo(
        TodoId(d["id"]),
        Title(d["title"]),
        Description(d["description"]),
        d["completed"],
        _parse_time(d["created_at"]),
        _parse_time(d["updated_at"]),
    )


def _parse_time(value: str) -> datetime:
    return datetime.strptime(value, _TIME_FORMAT).replace(tzinfo=UTC)
