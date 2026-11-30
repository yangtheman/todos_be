"""Infrastructure: EventPublisher that writes each domain event to the log."""

import logging

from todos.todo.domain.events import DomainEvent

log = logging.getLogger("todos.events")


class LoggingEventPublisher:
    def publish(self, events: list[DomainEvent]) -> None:
        for event in events:
            log.info("%r", event)
