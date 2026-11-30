package usecase

import (
	"context"
	"time"

	"todos/clean/internal/entity"
)

type CreateTodo struct {
	Repo TodoRepository
}

func (uc CreateTodo) Execute(ctx context.Context, in CreateTodoInput) (TodoOutput, error) {
	t, err := entity.NewTodo(in.Title, in.Description, time.Now().UTC())
	if err != nil {
		return TodoOutput{}, err
	}
	t, err = uc.Repo.Create(ctx, t)
	if err != nil {
		return TodoOutput{}, err
	}
	return toOutput(t), nil
}
