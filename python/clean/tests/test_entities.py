import unittest
from datetime import UTC, datetime, timedelta

from todos.entities.todo import Todo, ValidationError

NOW = datetime(2026, 11, 26, 10, 0, tzinfo=UTC)


class TodoTest(unittest.TestCase):
    def test_new_trims_title_and_defaults(self) -> None:
        todo = Todo.new(1, "  Buy milk  ", "", NOW)
        self.assertEqual(todo.title, "Buy milk")
        self.assertFalse(todo.completed)
        self.assertEqual(todo.created_at, todo.updated_at)

    def test_new_rejects_blank_title(self) -> None:
        with self.assertRaises(ValidationError):
            Todo.new(1, "   ", "", NOW)

    def test_title_length_limit(self) -> None:
        Todo.new(1, "a" * 200, "", NOW)
        with self.assertRaises(ValidationError):
            Todo.new(1, "a" * 201, "", NOW)

    def test_description_length_limit(self) -> None:
        Todo.new(1, "t", "d" * 2000, NOW)
        with self.assertRaises(ValidationError):
            Todo.new(1, "t", "d" * 2001, NOW)

    def test_update_applies_only_given_fields(self) -> None:
        todo = Todo.new(1, "Buy milk", "2% please", NOW)
        later = NOW + timedelta(minutes=1)
        todo.update(later, completed=True)
        self.assertTrue(todo.completed)
        self.assertEqual(todo.title, "Buy milk")
        self.assertEqual(todo.description, "2% please")
        self.assertEqual(todo.updated_at, later)

    def test_invalid_update_changes_nothing(self) -> None:
        todo = Todo.new(1, "Buy milk", "", NOW)
        with self.assertRaises(ValidationError):
            todo.update(NOW + timedelta(minutes=1), title="ok", description="d" * 2001)
        self.assertEqual(todo.title, "Buy milk")
        self.assertEqual(todo.updated_at, NOW)


if __name__ == "__main__":
    unittest.main()
