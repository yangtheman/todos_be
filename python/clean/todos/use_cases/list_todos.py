"""Use case: list all todos sorted by id."""

from todos.use_cases.dto import TodoOutput
from todos.use_cases.ports import TodoRepository


class ListTodos:
    def __init__(self, repo: TodoRepository) -> None:
        self._repo = repo

    def execute(self) -> list[TodoOutput]:
        todos = sorted(self._repo.list(), key=lambda t: t.id)
        return [TodoOutput.from_entity(t) for t in todos]
