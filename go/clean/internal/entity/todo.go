// Package entity is the innermost layer: the Todo record and its rules.
// It imports nothing from HTTP, JSON, or storage.
package entity

import (
	"strings"
	"time"
	"unicode/utf8"
)

const (
	MaxTitleLength       = 200
	MaxDescriptionLength = 2000
)

// ValidationError marks input that breaks an entity rule.
// Go has no exceptions: functions return an error value as the last result and
// callers check it. A distinct error type lets outer layers pick a status code
// with errors.As without parsing message strings.
type ValidationError struct {
	Message string
}

func (e *ValidationError) Error() string { return e.Message }

type Todo struct {
	ID          int64
	Title       string
	Description string
	Completed   bool
	CreatedAt   time.Time
	UpdatedAt   time.Time
}

// NewTodo builds a validated, not-yet-stored Todo. The repository assigns ID.
func NewTodo(title, description string, now time.Time) (Todo, error) {
	t := Todo{CreatedAt: now, UpdatedAt: now}
	if err := t.SetTitle(title); err != nil {
		return Todo{}, err
	}
	if err := t.SetDescription(description); err != nil {
		return Todo{}, err
	}
	return t, nil
}

// SetTitle trims and validates the title. It uses a pointer receiver (*Todo)
// because it modifies the struct; a value receiver would modify a copy.
func (t *Todo) SetTitle(title string) error {
	title = strings.TrimSpace(title)
	if title == "" {
		return &ValidationError{Message: "title must not be blank"}
	}
	// len() counts bytes; RuneCountInString counts characters.
	if utf8.RuneCountInString(title) > MaxTitleLength {
		return &ValidationError{Message: "title must be at most 200 characters"}
	}
	t.Title = title
	return nil
}

func (t *Todo) SetDescription(description string) error {
	if utf8.RuneCountInString(description) > MaxDescriptionLength {
		return &ValidationError{Message: "description must be at most 2000 characters"}
	}
	t.Description = description
	return nil
}
