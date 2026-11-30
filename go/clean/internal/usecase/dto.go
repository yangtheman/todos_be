package usecase

import (
	"time"

	"todos/clean/internal/entity"
)

type CreateTodoInput struct {
	Title       string
	Description string
}

// UpdateTodoInput uses pointers so a nil field means "not provided" and is left
// unchanged. A plain string or bool cannot tell "absent" from "" or false.
type UpdateTodoInput struct {
	ID          int64
	Title       *string
	Description *string
	Completed   *bool
}

// TodoOutput is what use cases return; outer layers never see entity.Todo.
type TodoOutput struct {
	ID          int64
	Title       string
	Description string
	Completed   bool
	CreatedAt   time.Time
	UpdatedAt   time.Time
}

func toOutput(t entity.Todo) TodoOutput {
	return TodoOutput{
		ID:          t.ID,
		Title:       t.Title,
		Description: t.Description,
		Completed:   t.Completed,
		CreatedAt:   t.CreatedAt,
		UpdatedAt:   t.UpdatedAt,
	}
}
