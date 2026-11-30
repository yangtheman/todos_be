"""Use case: apply a partial patch (title, description, completed) to a todo."""

from datetime import UTC, datetime

from todos.use_cases.dto import TodoNotFound, TodoOutput, UpdateTodoInput
from todos.use_cases.ports import TodoRepository


class UpdateTodo:
    def __init__(self, repo: TodoRepository) -> None:
        self._repo = repo

    def execute(self, input: UpdateTodoInput) -> TodoOutput:
        todo = self._repo.get(input.id)
        if todo is None:
            raise TodoNotFound(input.id)
        todo.update(datetime.now(UTC), title=input.title, description=input.description, completed=input.completed)
        if not self._repo.update(todo):
            raise TodoNotFound(input.id)  # deleted by another request in between
        return TodoOutput.from_entity(todo)
