"""Domain value objects. Immutable, and each validates itself on construction."""

from dataclasses import dataclass

from todos.todo.domain.errors import InvalidValue

TITLE_MAX = 200
DESCRIPTION_MAX = 2000


@dataclass(frozen=True)
class TodoId:
    value: int

    def __post_init__(self) -> None:
        if self.value < 1:
            raise InvalidValue("id must be a positive integer")


@dataclass(frozen=True)
class Title:
    value: str

    def __post_init__(self) -> None:
        # Frozen dataclasses block normal assignment; object.__setattr__ is the
        # standard way to normalize a field during construction.
        object.__setattr__(self, "value", self.value.strip())
        if not self.value:
            raise InvalidValue("title must not be blank")
        if len(self.value) > TITLE_MAX:
            raise InvalidValue(f"title must be at most {TITLE_MAX} characters")


@dataclass(frozen=True)
class Description:
    value: str = ""

    def __post_init__(self) -> None:
        if len(self.value) > DESCRIPTION_MAX:
            raise InvalidValue(f"description must be at most {DESCRIPTION_MAX} characters")
