package infrastructure

import (
	"context"
	"log/slog"

	"todos/ddd/internal/todo/domain"
)

// LogEventPublisher satisfies application.EventPublisher by logging each event.
type LogEventPublisher struct {
	Logger *slog.Logger
}

func (p LogEventPublisher) Publish(ctx context.Context, events []domain.Event) {
	for _, e := range events {
		p.Logger.InfoContext(ctx, "domain event", "name", e.EventName(), "event", e)
	}
}
