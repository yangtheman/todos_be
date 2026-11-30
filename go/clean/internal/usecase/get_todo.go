package usecase

import "context"

type GetTodo struct {
	Repo TodoRepository
}

func (uc GetTodo) Execute(ctx context.Context, id int64) (TodoOutput, error) {
	t, err := uc.Repo.Get(ctx, id)
	if err != nil {
		return TodoOutput{}, err
	}
	return toOutput(t), nil
}
