import unittest

from todos.todo.application.service import EditTodo, TodoApplicationService
from todos.todo.domain.errors import InvalidValue, TodoNotFound
from todos.todo.domain.events import DomainEvent, TodoCompleted, TodoCreated, TodoDeleted
from todos.todo.infrastructure.in_memory_repository import InMemoryTodoRepository


class RecordingPublisher:
    def __init__(self) -> None:
        self.events: list[DomainEvent] = []

    def publish(self, events: list[DomainEvent]) -> None:
        self.events.extend(events)


class TodoApplicationServiceTest(unittest.TestCase):
    def setUp(self) -> None:
        self.publisher = RecordingPublisher()
        self.service = TodoApplicationService(InMemoryTodoRepository(), self.publisher)
        self.todo_id = self.service.create_todo("Buy milk", "2% please").id.value

    def published(self) -> list[type]:
        return [type(e) for e in self.publisher.events]

    def test_edit_completes_todo_saves_and_publishes(self) -> None:
        todo = self.service.edit_todo(EditTodo(self.todo_id, completed=True))
        self.assertTrue(todo.completed)
        self.assertTrue(self.service.get_todo(self.todo_id).completed)
        self.assertEqual(self.published(), [TodoCreated, TodoCompleted])

    def test_invalid_edit_saves_and_publishes_nothing(self) -> None:
        with self.assertRaises(InvalidValue):
            self.service.edit_todo(EditTodo(self.todo_id, title=" ", completed=True))
        self.assertFalse(self.service.get_todo(self.todo_id).completed)
        self.assertEqual(self.published(), [TodoCreated])

    def test_delete_publishes_event_and_removes(self) -> None:
        self.service.delete_todo(self.todo_id)
        self.assertEqual(self.published(), [TodoCreated, TodoDeleted])
        with self.assertRaises(TodoNotFound):
            self.service.get_todo(self.todo_id)

    def test_edit_missing_raises_not_found(self) -> None:
        with self.assertRaises(TodoNotFound):
            self.service.edit_todo(EditTodo(999, completed=True))


if __name__ == "__main__":
    unittest.main()
