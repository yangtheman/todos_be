"""Use case: fetch one todo."""

from todos.use_cases.dto import TodoIdInput, TodoNotFound, TodoOutput
from todos.use_cases.ports import TodoRepository


class GetTodo:
    def __init__(self, repo: TodoRepository) -> None:
        self._repo = repo

    def execute(self, input: TodoIdInput) -> TodoOutput:
        todo = self._repo.get(input.id)
        if todo is None:
            raise TodoNotFound(input.id)
        return TodoOutput.from_entity(todo)
