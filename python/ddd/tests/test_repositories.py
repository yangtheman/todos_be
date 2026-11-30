"""Contract tests run against every TodoRepository implementation.

Redis tests skip when the redis package is missing or the server at REDIS_URL is unreachable.
"""

import os
import tempfile
import unittest
import uuid
from datetime import UTC, datetime, timedelta

from todos.todo.domain.todo import Todo
from todos.todo.domain.values import Description, Title, TodoId
from todos.todo.infrastructure.in_memory_repository import InMemoryTodoRepository
from todos.todo.infrastructure.sqlite_repository import SqliteTodoRepository

NOW = datetime(2026, 11, 26, 10, 0, tzinfo=UTC)
LATER = NOW + timedelta(minutes=1)


def state(todo: Todo | None) -> tuple | None:
    """Todo has no __eq__ (it is an entity), so compare its fields."""
    if todo is None:
        return None
    return (todo.id, todo.title, todo.description, todo.completed, todo.created_at, todo.updated_at)


class RepositoryContract:
    """Mixin: subclasses set self.repo in setUp."""

    repo: InMemoryTodoRepository  # any TodoRepository; typed for editor help only

    def new(self, title: str = "Buy milk") -> Todo:
        todo = Todo.create(self.repo.next_id(), Title(title), Description("2% please"), NOW)
        todo.pull_events()
        self.repo.save(todo)
        return todo

    def test_round_trip_without_events(self) -> None:
        todo = self.new()
        loaded = self.repo.find_by_id(todo.id)
        self.assertEqual(state(loaded), state(todo))
        assert loaded is not None
        self.assertEqual(loaded.pull_events(), [])

    def test_missing_returns_none(self) -> None:
        self.assertIsNone(self.repo.find_by_id(TodoId(999)))

    def test_find_all_sorted_by_id(self) -> None:
        ids = [self.new(f"t{i}").id for i in range(3)]
        self.assertEqual([t.id for t in self.repo.find_all()], ids)

    def test_save_updates_existing(self) -> None:
        todo = self.new()
        todo.rename(Title("Buy oat milk"), LATER)
        todo.complete(LATER)
        self.repo.save(todo)
        loaded = self.repo.find_by_id(todo.id)
        self.assertEqual(state(loaded), state(todo))
        self.assertEqual(len(self.repo.find_all()), 1)

    def test_delete(self) -> None:
        todo = self.new()
        self.repo.delete(todo.id)
        self.repo.delete(todo.id)  # deleting twice is a no-op
        self.assertIsNone(self.repo.find_by_id(todo.id))
        self.assertEqual(self.repo.find_all(), [])

    def test_ids_not_reused_after_delete(self) -> None:
        first = self.new()
        self.repo.delete(first.id)
        self.assertGreater(self.new().id.value, first.id.value)


class InMemoryRepositoryTest(RepositoryContract, unittest.TestCase):
    def setUp(self) -> None:
        self.repo = InMemoryTodoRepository()


class SqliteRepositoryTest(RepositoryContract, unittest.TestCase):
    def setUp(self) -> None:
        self.dir = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.dir.name, "todos.db")
        self.repo = SqliteTodoRepository(self.path)

    def tearDown(self) -> None:
        self.repo.close()
        self.dir.cleanup()

    def test_ids_not_reused_across_restart(self) -> None:
        kept, dropped = self.new("kept"), self.new("dropped")
        self.repo.delete(dropped.id)
        self.repo.close()
        self.repo = SqliteTodoRepository(self.path)
        self.assertEqual(state(self.repo.find_by_id(kept.id)), state(kept))
        self.assertGreater(self.new().id.value, dropped.id.value)


def _redis_repo(prefix: str):  # type: ignore[no-untyped-def]
    try:
        from todos.todo.infrastructure.redis_repository import RedisTodoRepository

        return RedisTodoRepository(os.environ.get("REDIS_URL", "redis://localhost:6380"), prefix)
    except Exception as e:  # ImportError or connection failure
        raise unittest.SkipTest(f"redis unavailable: {e}") from None


class RedisRepositoryTest(RepositoryContract, unittest.TestCase):
    def setUp(self) -> None:
        self.prefix = f"todos:python:ddd:test:{uuid.uuid4().hex}:"
        self.repo = _redis_repo(self.prefix)

    def tearDown(self) -> None:
        keys = self.repo._r.keys(f"{self.prefix}*")
        if keys:
            self.repo._r.delete(*keys)
        self.repo.close()

    def test_key_layout(self) -> None:
        todo = self.new()
        r, n = self.repo._r, todo.id.value
        self.assertEqual(r.get(f"{self.prefix}next_id"), str(n))
        self.assertIn('"title": "Buy milk"', r.get(f"{self.prefix}todo:{n}"))
        self.assertEqual(r.zrange(f"{self.prefix}ids", 0, -1, withscores=True), [(str(n), float(n))])
        self.repo.delete(todo.id)
        self.assertEqual(r.zcard(f"{self.prefix}ids"), 0)
        self.assertFalse(r.exists(f"{self.prefix}todo:{n}"))


if __name__ == "__main__":
    unittest.main()
