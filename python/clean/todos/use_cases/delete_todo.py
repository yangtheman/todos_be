"""Use case: delete a todo."""

from todos.use_cases.dto import TodoIdInput, TodoNotFound
from todos.use_cases.ports import TodoRepository


class DeleteTodo:
    def __init__(self, repo: TodoRepository) -> None:
        self._repo = repo

    def execute(self, input: TodoIdInput) -> None:
        if not self._repo.delete(input.id):
            raise TodoNotFound(input.id)
