package domain

import "errors"

// Go has no exceptions: operations that can fail return an error as their last
// result and the caller checks it. Failure is part of the function signature.

// ErrTodoNotFound is returned by the repository when no todo has the id.
var ErrTodoNotFound = errors.New("todo not found")

// ValidationError is returned when input breaks a value object's rule.
// Callers detect it with errors.As instead of comparing message strings.
type ValidationError struct {
	Message string
}

func (e *ValidationError) Error() string { return e.Message }
