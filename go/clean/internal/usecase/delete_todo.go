package usecase

import "context"

type DeleteTodo struct {
	Repo TodoRepository
}

func (uc DeleteTodo) Execute(ctx context.Context, id int64) error {
	return uc.Repo.Delete(ctx, id)
}
