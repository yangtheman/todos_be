"""Interface adapter: Redis implementation of the TodoRepository port (redis-py).

Keys, under a prefix:
  <prefix>next_id    counter, INCR allocates an id
  <prefix>todo:<id>  the todo as JSON, same shape as the API resource
  <prefix>ids        sorted set, member and score = id
"""

import json
from datetime import UTC, datetime
from typing import Any

import redis

from todos.entities.todo import Todo

_TIME_FORMAT = "%Y-%m-%dT%H:%M:%SZ"


class RedisTodoRepository:
    """redis-py clients hold a connection pool and are safe to share across threads."""

    def __init__(self, url: str, prefix: str) -> None:
        self._r = redis.Redis.from_url(url, decode_responses=True)
        self._r.ping()  # fail at startup, not on the first request
        self._prefix = prefix

    def _key(self, id: int) -> str:
        return f"{self._prefix}todo:{id}"

    @property
    def _ids(self) -> str:
        return f"{self._prefix}ids"

    def next_id(self) -> int:
        return int(self._r.incr(f"{self._prefix}next_id"))

    def add(self, todo: Todo) -> None:
        # pipeline() wraps the commands in MULTI/EXEC, so the JSON and the index change together.
        with self._r.pipeline() as p:
            p.set(self._key(todo.id), _to_json(todo))
            p.zadd(self._ids, {str(todo.id): todo.id})
            p.execute()

    def get(self, id: int) -> Todo | None:
        raw = self._r.get(self._key(id))
        return _from_json(raw) if raw else None

    def list(self) -> list[Todo]:
        ids = self._r.zrange(self._ids, 0, -1)
        if not ids:
            return []
        raws = self._r.mget([self._key(int(i)) for i in ids])
        return [_from_json(raw) for raw in raws if raw]  # skip one deleted between the two calls

    def update(self, todo: Todo) -> bool:
        # XX: only set if the key exists, so a todo deleted meanwhile is not recreated.
        return bool(self._r.set(self._key(todo.id), _to_json(todo), xx=True))

    def delete(self, id: int) -> bool:
        with self._r.pipeline() as p:
            p.delete(self._key(id))
            p.zrem(self._ids, str(id))
            deleted, _ = p.execute()
        return deleted > 0

    def close(self) -> None:
        self._r.close()


def _to_json(todo: Todo) -> str:
    return json.dumps(
        {
            "id": todo.id,
            "title": todo.title,
            "description": todo.description,
            "completed": todo.completed,
            "created_at": todo.created_at.astimezone(UTC).strftime(_TIME_FORMAT),
            "updated_at": todo.updated_at.astimezone(UTC).strftime(_TIME_FORMAT),
        }
    )


def _from_json(raw: str) -> Todo:
    d: dict[str, Any] = json.loads(raw)
    return Todo(
        id=d["id"],
        title=d["title"],
        description=d["description"],
        completed=d["completed"],
        created_at=_parse_time(d["created_at"]),
        updated_at=_parse_time(d["updated_at"]),
    )


def _parse_time(value: str) -> datetime:
    return datetime.strptime(value, _TIME_FORMAT).replace(tzinfo=UTC)
