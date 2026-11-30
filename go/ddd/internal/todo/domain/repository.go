package domain

import "context"

// TodoRepository stores whole aggregates. The interface lives in the domain,
// the package that needs it. Go interfaces are satisfied implicitly: the
// in-memory repository in infrastructure has these methods and never names
// this interface, so the domain never imports infrastructure.
//
// context.Context comes first in every method. It carries cancellation and
// deadlines from the HTTP request down to storage.
type TodoRepository interface {
	NextID(ctx context.Context) (TodoID, error)
	FindByID(ctx context.Context, id TodoID) (*Todo, error)
	FindAll(ctx context.Context) ([]*Todo, error)
	Save(ctx context.Context, todo *Todo) error
	Delete(ctx context.Context, id TodoID) error
}
