"""Use case: create a todo."""

from datetime import UTC, datetime

from todos.entities.todo import Todo, check_description, normalize_title
from todos.use_cases.dto import CreateTodoInput, TodoOutput
from todos.use_cases.ports import TodoRepository


class CreateTodo:
    def __init__(self, repo: TodoRepository) -> None:
        self._repo = repo

    def execute(self, input: CreateTodoInput) -> TodoOutput:
        # Validate before taking an id so a rejected request does not consume one.
        title = normalize_title(input.title)
        description = check_description(input.description)
        todo = Todo.new(self._repo.next_id(), title, description, datetime.now(UTC))
        self._repo.add(todo)
        return TodoOutput.from_entity(todo)
