import unittest

from todos.adapters.in_memory_repository import InMemoryTodoRepository
from todos.entities.todo import ValidationError
from todos.use_cases.create_todo import CreateTodo
from todos.use_cases.dto import CreateTodoInput, TodoIdInput, TodoNotFound, UpdateTodoInput
from todos.use_cases.get_todo import GetTodo
from todos.use_cases.update_todo import UpdateTodo


class UpdateTodoTest(unittest.TestCase):
    def setUp(self) -> None:
        self.repo = InMemoryTodoRepository()
        self.created = CreateTodo(self.repo).execute(CreateTodoInput("Buy milk", "2% please"))
        self.update = UpdateTodo(self.repo)

    def test_completes_todo_and_persists(self) -> None:
        out = self.update.execute(UpdateTodoInput(self.created.id, completed=True))
        self.assertTrue(out.completed)
        self.assertEqual(out.title, "Buy milk")
        self.assertTrue(GetTodo(self.repo).execute(TodoIdInput(self.created.id)).completed)

    def test_missing_todo_raises_not_found(self) -> None:
        with self.assertRaises(TodoNotFound):
            self.update.execute(UpdateTodoInput(999, completed=True))

    def test_invalid_title_is_not_saved(self) -> None:
        with self.assertRaises(ValidationError):
            self.update.execute(UpdateTodoInput(self.created.id, title=""))
        self.assertEqual(GetTodo(self.repo).execute(TodoIdInput(self.created.id)).title, "Buy milk")


if __name__ == "__main__":
    unittest.main()
