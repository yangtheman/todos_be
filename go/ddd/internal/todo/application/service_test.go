// External test package (application_test) so it can use the infrastructure
// repository without an import cycle.
package application_test

import (
	"context"
	"errors"
	"reflect"
	"testing"

	"todos/ddd/internal/todo/application"
	"todos/ddd/internal/todo/domain"
	"todos/ddd/internal/todo/infrastructure"
)

// recordingPublisher satisfies application.EventPublisher just by having Publish.
type recordingPublisher struct{ names []string }

func (p *recordingPublisher) Publish(_ context.Context, events []domain.Event) {
	for _, e := range events {
		p.names = append(p.names, e.EventName())
	}
}

func ptr[T any](v T) *T { return &v }

func TestUpdateTodo(t *testing.T) {
	tests := []struct {
		name          string
		id            int64
		cmd           application.UpdateTodoCommand
		wantTitle     string
		wantCompleted bool
		wantEvents    []string
		wantNotFound  bool
		wantInvalid   bool
	}{
		{name: "complete", id: 1, cmd: application.UpdateTodoCommand{Completed: ptr(true)}, wantTitle: "Buy milk", wantCompleted: true, wantEvents: []string{"TodoCompleted"}},
		{name: "rename", id: 1, cmd: application.UpdateTodoCommand{Title: ptr("Buy oat milk")}, wantTitle: "Buy oat milk", wantEvents: []string{"TodoRenamed"}},
		{name: "reopen open todo publishes nothing", id: 1, cmd: application.UpdateTodoCommand{Completed: ptr(false)}, wantTitle: "Buy milk"},
		{name: "blank title", id: 1, cmd: application.UpdateTodoCommand{Title: ptr(" ")}, wantInvalid: true},
		{name: "missing todo", id: 99, cmd: application.UpdateTodoCommand{Completed: ptr(true)}, wantNotFound: true},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			ctx := context.Background()
			pub := &recordingPublisher{}
			svc := application.NewTodoApplicationService(infrastructure.NewMemoryTodoRepository(), pub)
			if _, err := svc.CreateTodo(ctx, "Buy milk", ""); err != nil {
				t.Fatal(err)
			}
			pub.names = nil // ignore TodoCreated

			got, err := svc.UpdateTodo(ctx, tc.id, tc.cmd)

			var ve *domain.ValidationError
			switch {
			case tc.wantNotFound:
				if !errors.Is(err, domain.ErrTodoNotFound) {
					t.Fatalf("want ErrTodoNotFound, got %v", err)
				}
				return
			case tc.wantInvalid:
				if !errors.As(err, &ve) {
					t.Fatalf("want ValidationError, got %v", err)
				}
				return
			case err != nil:
				t.Fatalf("unexpected error: %v", err)
			}
			if got.Title != tc.wantTitle || got.Completed != tc.wantCompleted {
				t.Errorf("got %+v", got)
			}
			if !reflect.DeepEqual(pub.names, tc.wantEvents) {
				t.Errorf("published %v, want %v", pub.names, tc.wantEvents)
			}
		})
	}
}
