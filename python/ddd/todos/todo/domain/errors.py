"""Domain errors."""


class DomainError(Exception):
    pass


class InvalidValue(DomainError):
    """A value object rejected its input."""


class TodoNotFound(DomainError):
    def __init__(self, todo_id: int) -> None:
        super().__init__(f"todo {todo_id} not found")
