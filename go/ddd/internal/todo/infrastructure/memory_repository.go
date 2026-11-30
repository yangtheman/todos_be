// Package infrastructure holds the technical adapters for the todo context:
// in-memory repository, logging event publisher, and HTTP interface.
//
// It sits under internal/, which the Go toolchain makes importable only from
// inside this module.
package infrastructure

import (
	"context"
	"sort"
	"sync"

	"todos/ddd/internal/todo/domain"
)

// MemoryTodoRepository satisfies domain.TodoRepository implicitly.
type MemoryTodoRepository struct {
	// RWMutex: many concurrent readers, one exclusive writer. net/http serves
	// each request on its own goroutine, so the map must be guarded.
	mu     sync.RWMutex
	todos  map[domain.TodoID]domain.Todo
	lastID domain.TodoID
}

func NewMemoryTodoRepository() *MemoryTodoRepository {
	return &MemoryTodoRepository{todos: make(map[domain.TodoID]domain.Todo)}
}

func (r *MemoryTodoRepository) NextID(_ context.Context) (domain.TodoID, error) {
	r.mu.Lock()
	// defer runs at function return on every path, so the lock is never leaked.
	defer r.mu.Unlock()
	// Only ever increments, so deleted ids are not reused.
	r.lastID++
	return r.lastID, nil
}

// FindByID returns a copy, so changes reach the store only through Save.
func (r *MemoryTodoRepository) FindByID(_ context.Context, id domain.TodoID) (*domain.Todo, error) {
	r.mu.RLock()
	defer r.mu.RUnlock()
	t, ok := r.todos[id]
	if !ok {
		return nil, domain.ErrTodoNotFound
	}
	return &t, nil
}

func (r *MemoryTodoRepository) FindAll(_ context.Context) ([]*domain.Todo, error) {
	r.mu.RLock()
	defer r.mu.RUnlock()
	out := make([]*domain.Todo, 0, len(r.todos))
	for _, t := range r.todos {
		// Since Go 1.22 each iteration gets a fresh t, so &t is a distinct copy.
		out = append(out, &t)
	}
	// Map iteration order is random in Go; the API requires id order.
	sort.Slice(out, func(i, j int) bool { return out[i].ID() < out[j].ID() })
	return out, nil
}

// Save stores a copy of the aggregate. The application service pulls events
// before calling Save, so the stored copy carries none.
func (r *MemoryTodoRepository) Save(_ context.Context, todo *domain.Todo) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.todos[todo.ID()] = *todo
	return nil
}

func (r *MemoryTodoRepository) Delete(_ context.Context, id domain.TodoID) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	if _, ok := r.todos[id]; !ok {
		return domain.ErrTodoNotFound
	}
	delete(r.todos, id)
	return nil
}
