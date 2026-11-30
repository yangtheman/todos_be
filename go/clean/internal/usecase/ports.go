// Package usecase holds one type per application operation. It depends only on
// the entity package; storage is reached through the TodoRepository port below.
package usecase

import (
	"context"
	"errors"

	"todos/clean/internal/entity"
)

// ErrTodoNotFound is returned when no todo has the requested id.
var ErrTodoNotFound = errors.New("todo not found")

// TodoRepository is the port the use cases need. In Go, interfaces are declared
// by the package that uses them, not the one that implements them. Any type with
// these methods satisfies it implicitly (no "implements" keyword), so the memory
// adapter can depend on this package while this package never imports the adapter.
//
// Every method takes a context.Context first. Go uses it to carry cancellation
// and deadlines down the call chain, so a slow store can stop work when the HTTP
// client disconnects.
type TodoRepository interface {
	List(ctx context.Context) ([]entity.Todo, error)
	Get(ctx context.Context, id int64) (entity.Todo, error)
	// Create assigns the next id and stores the todo.
	Create(ctx context.Context, todo entity.Todo) (entity.Todo, error)
	Update(ctx context.Context, todo entity.Todo) error
	Delete(ctx context.Context, id int64) error
}
