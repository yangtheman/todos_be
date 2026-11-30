// Package memory implements the usecase.TodoRepository port with a map.
//
// Code under internal/ can only be imported by packages inside this module;
// the Go toolchain enforces it. That keeps these packages private to the app.
package memory

import (
	"context"
	"sort"
	"sync"

	"todos/clean/internal/entity"
	"todos/clean/internal/usecase"
)

// TodoRepository never declares that it implements usecase.TodoRepository.
// It has the right methods, so Go accepts it wherever that interface is expected.
type TodoRepository struct {
	// RWMutex lets many readers in at once but gives writers exclusive access.
	// net/http runs each request on its own goroutine, so the map needs a lock.
	mu     sync.RWMutex
	todos  map[int64]entity.Todo
	lastID int64
}

func NewTodoRepository() *TodoRepository {
	return &TodoRepository{todos: make(map[int64]entity.Todo)}
}

func (r *TodoRepository) List(_ context.Context) ([]entity.Todo, error) {
	r.mu.RLock()
	// defer runs when the function returns, on every path, so the lock is
	// always released even if a later line returns early or panics.
	defer r.mu.RUnlock()
	out := make([]entity.Todo, 0, len(r.todos))
	for _, t := range r.todos {
		out = append(out, t)
	}
	// Go map iteration order is random, so sort to meet the API contract.
	sort.Slice(out, func(i, j int) bool { return out[i].ID < out[j].ID })
	return out, nil
}

func (r *TodoRepository) Get(_ context.Context, id int64) (entity.Todo, error) {
	r.mu.RLock()
	defer r.mu.RUnlock()
	t, ok := r.todos[id]
	if !ok {
		return entity.Todo{}, usecase.ErrTodoNotFound
	}
	return t, nil
}

func (r *TodoRepository) Create(_ context.Context, t entity.Todo) (entity.Todo, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	// lastID only grows, so deleted ids are never reused.
	r.lastID++
	t.ID = r.lastID
	r.todos[t.ID] = t
	return t, nil
}

func (r *TodoRepository) Update(_ context.Context, t entity.Todo) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	if _, ok := r.todos[t.ID]; !ok {
		return usecase.ErrTodoNotFound
	}
	r.todos[t.ID] = t
	return nil
}

func (r *TodoRepository) Delete(_ context.Context, id int64) error {
	r.mu.Lock()
	defer r.mu.Unlock()
	if _, ok := r.todos[id]; !ok {
		return usecase.ErrTodoNotFound
	}
	delete(r.todos, id)
	return nil
}
