"""Entity layer: the Todo record and its rules. Imports nothing from outer layers."""

from dataclasses import dataclass
from datetime import datetime

TITLE_MAX = 200
DESCRIPTION_MAX = 2000


class ValidationError(Exception):
    """A value breaks a Todo rule."""


def normalize_title(title: str) -> str:
    trimmed = title.strip()
    if not trimmed:
        raise ValidationError("title must not be blank")
    if len(trimmed) > TITLE_MAX:
        raise ValidationError(f"title must be at most {TITLE_MAX} characters")
    return trimmed


def check_description(description: str) -> str:
    if len(description) > DESCRIPTION_MAX:
        raise ValidationError(f"description must be at most {DESCRIPTION_MAX} characters")
    return description


@dataclass
class Todo:
    id: int
    title: str
    description: str
    completed: bool
    created_at: datetime
    updated_at: datetime

    @classmethod
    def new(cls, id: int, title: str, description: str, now: datetime) -> "Todo":
        return cls(
            id=id,
            title=normalize_title(title),
            description=check_description(description),
            completed=False,
            created_at=now,
            updated_at=now,
        )

    def update(
        self,
        now: datetime,
        title: str | None = None,
        description: str | None = None,
        completed: bool | None = None,
    ) -> None:
        """Apply a partial change. Validates every field before mutating any."""
        new_title = normalize_title(title) if title is not None else self.title
        new_description = check_description(description) if description is not None else self.description
        self.title = new_title
        self.description = new_description
        if completed is not None:
            self.completed = completed
        self.updated_at = now
