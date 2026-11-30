package usecase

import (
	"context"
	"time"
)

// UpdateTodo applies a partial patch: only non-nil input fields change.
type UpdateTodo struct {
	Repo TodoRepository
}

func (uc UpdateTodo) Execute(ctx context.Context, in UpdateTodoInput) (TodoOutput, error) {
	t, err := uc.Repo.Get(ctx, in.ID)
	if err != nil {
		return TodoOutput{}, err
	}
	// t is a copy, so a validation failure below leaves the stored todo untouched.
	if in.Title != nil {
		if err := t.SetTitle(*in.Title); err != nil {
			return TodoOutput{}, err
		}
	}
	if in.Description != nil {
		if err := t.SetDescription(*in.Description); err != nil {
			return TodoOutput{}, err
		}
	}
	if in.Completed != nil {
		t.Completed = *in.Completed
	}
	t.UpdatedAt = time.Now().UTC()
	if err := uc.Repo.Update(ctx, t); err != nil {
		return TodoOutput{}, err
	}
	return toOutput(t), nil
}
