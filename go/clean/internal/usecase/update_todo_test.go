// The _test suffix makes this an external test package: it can import the
// memory adapter without creating an import cycle.
package usecase_test

import (
	"context"
	"errors"
	"testing"

	"todos/clean/internal/adapter/memory"
	"todos/clean/internal/entity"
	"todos/clean/internal/usecase"
)

func ptr[T any](v T) *T { return &v }

func TestUpdateTodo(t *testing.T) {
	tests := []struct {
		name          string
		in            usecase.UpdateTodoInput
		wantTitle     string
		wantCompleted bool
		wantErr       error // nil, usecase.ErrTodoNotFound, or a *entity.ValidationError marker
	}{
		{name: "rename keeps other fields", in: usecase.UpdateTodoInput{ID: 1, Title: ptr("Buy oat milk")}, wantTitle: "Buy oat milk"},
		{name: "complete", in: usecase.UpdateTodoInput{ID: 1, Completed: ptr(true)}, wantTitle: "Buy milk", wantCompleted: true},
		{name: "blank title rejected", in: usecase.UpdateTodoInput{ID: 1, Title: ptr("")}, wantErr: &entity.ValidationError{}},
		{name: "missing id", in: usecase.UpdateTodoInput{ID: 99, Completed: ptr(true)}, wantErr: usecase.ErrTodoNotFound},
	}
	for _, tc := range tests {
		t.Run(tc.name, func(t *testing.T) {
			ctx := context.Background()
			repo := memory.NewTodoRepository()
			if _, err := (usecase.CreateTodo{Repo: repo}).Execute(ctx, usecase.CreateTodoInput{Title: "Buy milk"}); err != nil {
				t.Fatal(err)
			}

			got, err := usecase.UpdateTodo{Repo: repo}.Execute(ctx, tc.in)

			switch want := tc.wantErr.(type) {
			case nil:
				if err != nil {
					t.Fatalf("unexpected error: %v", err)
				}
			case *entity.ValidationError:
				if !errors.As(err, &want) {
					t.Fatalf("want ValidationError, got %v", err)
				}
				return
			default:
				if !errors.Is(err, want) {
					t.Fatalf("want %v, got %v", want, err)
				}
				return
			}
			if got.Title != tc.wantTitle || got.Completed != tc.wantCompleted {
				t.Errorf("got %+v", got)
			}
		})
	}
}
