"""Contract tests run against every TodoRepository adapter.

Redis tests skip when the redis package is missing or the server at REDIS_URL is unreachable.
"""

import os
import tempfile
import unittest
import uuid
from datetime import UTC, datetime, timedelta

from todos.adapters.in_memory_repository import InMemoryTodoRepository
from todos.adapters.sqlite_repository import SqliteTodoRepository
from todos.entities.todo import Todo

NOW = datetime(2026, 11, 26, 10, 0, tzinfo=UTC)


class RepositoryContract:
    """Mixin: subclasses set self.repo in setUp."""

    repo: InMemoryTodoRepository  # any TodoRepository; typed for editor help only

    def new(self, title: str = "Buy milk") -> Todo:
        todo = Todo.new(self.repo.next_id(), title, "2% please", NOW)
        self.repo.add(todo)
        return todo

    def test_round_trip(self) -> None:
        todo = self.new()
        self.assertEqual(self.repo.get(todo.id), todo)

    def test_missing_returns_none(self) -> None:
        self.assertIsNone(self.repo.get(999))

    def test_list_sorted_by_id(self) -> None:
        ids = [self.new(f"t{i}").id for i in range(3)]
        self.assertEqual([t.id for t in self.repo.list()], ids)

    def test_update(self) -> None:
        todo = self.new()
        todo.update(NOW + timedelta(minutes=1), title="Buy oat milk", completed=True)
        self.assertTrue(self.repo.update(todo))
        got = self.repo.get(todo.id)
        assert got is not None
        self.assertEqual((got.title, got.completed, got.updated_at), ("Buy oat milk", True, todo.updated_at))
        self.assertEqual(got.created_at, NOW)

    def test_update_missing_returns_false_and_does_not_insert(self) -> None:
        ghost = Todo.new(self.repo.next_id(), "ghost", "", NOW)
        self.assertFalse(self.repo.update(ghost))
        self.assertIsNone(self.repo.get(ghost.id))

    def test_delete(self) -> None:
        todo = self.new()
        self.assertTrue(self.repo.delete(todo.id))
        self.assertFalse(self.repo.delete(todo.id))
        self.assertIsNone(self.repo.get(todo.id))
        self.assertEqual(self.repo.list(), [])

    def test_ids_not_reused_after_delete(self) -> None:
        first = self.new()
        self.repo.delete(first.id)
        self.assertGreater(self.new().id, first.id)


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
        self.assertEqual(self.repo.get(kept.id), kept)
        self.assertGreater(self.new().id, dropped.id)


def _redis_repo(prefix: str):  # type: ignore[no-untyped-def]
    try:
        from todos.adapters.redis_repository import RedisTodoRepository

        return RedisTodoRepository(os.environ.get("REDIS_URL", "redis://localhost:6380"), prefix)
    except Exception as e:  # ImportError or connection failure
        raise unittest.SkipTest(f"redis unavailable: {e}") from None


class RedisRepositoryTest(RepositoryContract, unittest.TestCase):
    def setUp(self) -> None:
        self.prefix = f"todos:python:clean:test:{uuid.uuid4().hex}:"
        self.repo = _redis_repo(self.prefix)

    def tearDown(self) -> None:
        keys = self.repo._r.keys(f"{self.prefix}*")
        if keys:
            self.repo._r.delete(*keys)
        self.repo.close()

    def test_key_layout(self) -> None:
        todo = self.new()
        r = self.repo._r
        self.assertEqual(r.get(f"{self.prefix}next_id"), str(todo.id))
        self.assertIn('"title": "Buy milk"', r.get(f"{self.prefix}todo:{todo.id}"))
        self.assertEqual(r.zrange(f"{self.prefix}ids", 0, -1, withscores=True), [(str(todo.id), float(todo.id))])
        self.repo.delete(todo.id)
        self.assertEqual(r.zcard(f"{self.prefix}ids"), 0)
        self.assertFalse(r.exists(f"{self.prefix}todo:{todo.id}"))


if __name__ == "__main__":
    unittest.main()
