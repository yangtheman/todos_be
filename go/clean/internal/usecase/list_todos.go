package usecase

import "context"

type ListTodos struct {
	Repo TodoRepository
}

func (uc ListTodos) Execute(ctx context.Context) ([]TodoOutput, error) {
	todos, err := uc.Repo.List(ctx)
	if err != nil {
		return nil, err
	}
	// make with length 0 (not a nil slice) so JSON encodes [] instead of null.
	out := make([]TodoOutput, 0, len(todos))
	for _, t := range todos {
		out = append(out, toOutput(t))
	}
	return out, nil
}
