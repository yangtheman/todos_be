// Package application coordinates use of the domain: load an aggregate, call
// its behavior, save it, then publish the events it recorded. It holds no
// business rules of its own.
package application

import (
	"context"
	"time"

	"todos/ddd/internal/todo/domain"
)

// EventPublisher is declared here, by its consumer. Infrastructure provides a
// type with a matching Publish method and Go wires them up implicitly.
type EventPublisher interface {
	Publish(ctx context.Context, events []domain.Event)
}

// TodoDTO is the read model returned to callers, so the HTTP layer never holds
// an aggregate it could call behavior on.
type TodoDTO struct {
	ID          int64
	Title       string
	Description string
	Completed   bool
	CreatedAt   time.Time
	UpdatedAt   time.Time
}

// UpdateTodoCommand fields are pointers: nil means "not provided".
type UpdateTodoCommand struct {
	Title       *string
	Description *string
	Completed   *bool
}

type TodoApplicationService struct {
	repo      domain.TodoRepository
	publisher EventPublisher
	now       func() time.Time
}

func NewTodoApplicationService(repo domain.TodoRepository, publisher EventPublisher) *TodoApplicationService {
	return &TodoApplicationService{
		repo:      repo,
		publisher: publisher,
		now:       func() time.Time { return time.Now().UTC() },
	}
}

func (s *TodoApplicationService) ListTodos(ctx context.Context) ([]TodoDTO, error) {
	todos, err := s.repo.FindAll(ctx)
	if err != nil {
		return nil, err
	}
	// Length-0 slice, not nil, so JSON renders [] instead of null.
	out := make([]TodoDTO, 0, len(todos))
	for _, t := range todos {
		out = append(out, toDTO(t))
	}
	return out, nil
}

func (s *TodoApplicationService) GetTodo(ctx context.Context, id int64) (TodoDTO, error) {
	t, err := s.repo.FindByID(ctx, domain.TodoID(id))
	if err != nil {
		return TodoDTO{}, err
	}
	return toDTO(t), nil
}

func (s *TodoApplicationService) CreateTodo(ctx context.Context, title, description string) (TodoDTO, error) {
	t, err := domain.NewTitle(title)
	if err != nil {
		return TodoDTO{}, err
	}
	d, err := domain.NewDescription(description)
	if err != nil {
		return TodoDTO{}, err
	}
	id, err := s.repo.NextID(ctx)
	if err != nil {
		return TodoDTO{}, err
	}
	todo := domain.CreateTodo(id, t, d, s.now())
	if err := s.saveAndPublish(ctx, todo); err != nil {
		return TodoDTO{}, err
	}
	return toDTO(todo), nil
}

// UpdateTodo translates a PATCH into domain verbs: rename, changeDescription,
// complete, reopen. Value objects are built first so a bad title is rejected
// before the aggregate is touched.
func (s *TodoApplicationService) UpdateTodo(ctx context.Context, id int64, cmd UpdateTodoCommand) (TodoDTO, error) {
	var (
		title       *domain.Title
		description *domain.Description
	)
	if cmd.Title != nil {
		t, err := domain.NewTitle(*cmd.Title)
		if err != nil {
			return TodoDTO{}, err
		}
		title = &t
	}
	if cmd.Description != nil {
		d, err := domain.NewDescription(*cmd.Description)
		if err != nil {
			return TodoDTO{}, err
		}
		description = &d
	}

	todo, err := s.repo.FindByID(ctx, domain.TodoID(id))
	if err != nil {
		return TodoDTO{}, err
	}
	now := s.now()
	if title != nil {
		todo.Rename(*title, now)
	}
	if description != nil {
		todo.ChangeDescription(*description, now)
	}
	if cmd.Completed != nil {
		if *cmd.Completed {
			todo.Complete(now)
		} else {
			todo.Reopen(now)
		}
	}
	if err := s.saveAndPublish(ctx, todo); err != nil {
		return TodoDTO{}, err
	}
	return toDTO(todo), nil
}

func (s *TodoApplicationService) DeleteTodo(ctx context.Context, id int64) error {
	todo, err := s.repo.FindByID(ctx, domain.TodoID(id))
	if err != nil {
		return err
	}
	todo.Delete(s.now())
	events := todo.PullEvents()
	if err := s.repo.Delete(ctx, todo.ID()); err != nil {
		return err
	}
	s.publisher.Publish(ctx, events)
	return nil
}

// saveAndPublish publishes events only after the save succeeds, so listeners
// never hear about a change that was not stored.
func (s *TodoApplicationService) saveAndPublish(ctx context.Context, todo *domain.Todo) error {
	events := todo.PullEvents()
	if err := s.repo.Save(ctx, todo); err != nil {
		return err
	}
	s.publisher.Publish(ctx, events)
	return nil
}

func toDTO(t *domain.Todo) TodoDTO {
	return TodoDTO{
		ID:          int64(t.ID()),
		Title:       t.Title().String(),
		Description: t.Description().String(),
		Completed:   t.Completed(),
		CreatedAt:   t.CreatedAt(),
		UpdatedAt:   t.UpdatedAt(),
	}
}
