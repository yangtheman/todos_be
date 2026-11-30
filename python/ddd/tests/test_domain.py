import unittest
from dataclasses import FrozenInstanceError
from datetime import UTC, datetime, timedelta

from todos.todo.domain.errors import InvalidValue
from todos.todo.domain.events import TodoCompleted, TodoCreated, TodoRenamed, TodoReopened
from todos.todo.domain.todo import Todo
from todos.todo.domain.values import Description, Title, TodoId

NOW = datetime(2026, 11, 26, 10, 0, tzinfo=UTC)
LATER = NOW + timedelta(minutes=1)


class ValueObjectTest(unittest.TestCase):
    def test_title_is_trimmed(self) -> None:
        self.assertEqual(Title("  Buy milk  ").value, "Buy milk")

    def test_title_rejects_blank_and_too_long(self) -> None:
        for raw in ("", "   ", "a" * 201):
            with self.subTest(raw=raw[:10]), self.assertRaises(InvalidValue):
                Title(raw)
        Title("a" * 200)

    def test_description_limit(self) -> None:
        Description("d" * 2000)
        with self.assertRaises(InvalidValue):
            Description("d" * 2001)

    def test_todo_id_must_be_positive(self) -> None:
        with self.assertRaises(InvalidValue):
            TodoId(0)

    def test_value_objects_are_immutable_and_compare_by_value(self) -> None:
        title = Title("Buy milk")
        with self.assertRaises(FrozenInstanceError):
            title.value = "x"  # type: ignore[misc]
        self.assertEqual(title, Title(" Buy milk "))


class TodoAggregateTest(unittest.TestCase):
    def new_todo(self) -> Todo:
        return Todo.create(TodoId(1), Title("Buy milk"), Description(), NOW)

    def test_create_records_event(self) -> None:
        todo = self.new_todo()
        self.assertFalse(todo.completed)
        self.assertEqual([type(e) for e in todo.pull_events()], [TodoCreated])
        self.assertEqual(todo.pull_events(), [])

    def test_complete_and_reopen(self) -> None:
        todo = self.new_todo()
        todo.pull_events()
        todo.complete(LATER)
        todo.complete(LATER)  # already done: no second event
        todo.reopen(LATER)
        self.assertFalse(todo.completed)
        self.assertEqual(todo.updated_at, LATER)
        self.assertEqual([type(e) for e in todo.pull_events()], [TodoCompleted, TodoReopened])

    def test_rename_records_event_only_on_change(self) -> None:
        todo = self.new_todo()
        todo.pull_events()
        todo.rename(Title("Buy milk"), LATER)
        self.assertEqual(todo.pull_events(), [])
        todo.rename(Title("Buy oat milk"), LATER)
        self.assertEqual(todo.title, Title("Buy oat milk"))
        self.assertEqual([type(e) for e in todo.pull_events()], [TodoRenamed])


if __name__ == "__main__":
    unittest.main()
