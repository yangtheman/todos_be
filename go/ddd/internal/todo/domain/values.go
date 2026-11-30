// Package domain is the model of the todo bounded context: the Todo aggregate,
// its value objects, domain events, errors, and the repository interface.
package domain

import (
	"strings"
	"unicode/utf8"
)

const (
	MaxTitleLength       = 200
	MaxDescriptionLength = 2000
)

// TodoID identifies a Todo. A named type stops a plain int64 (a count, a page
// number) from being passed where an id is expected.
type TodoID int64

// Title is a value object. Its field is unexported (lowercase), so code outside
// this package can only get a Title through NewTitle, which validates. An
// invalid Title cannot exist.
type Title struct {
	value string
}

func NewTitle(raw string) (Title, error) {
	v := strings.TrimSpace(raw)
	if v == "" {
		return Title{}, &ValidationError{Message: "title must not be blank"}
	}
	// len() counts bytes; RuneCountInString counts characters.
	if utf8.RuneCountInString(v) > MaxTitleLength {
		return Title{}, &ValidationError{Message: "title must be at most 200 characters"}
	}
	return Title{value: v}, nil
}

func (t Title) String() string { return t.value }

// Description is a value object; the zero value is the empty description.
type Description struct {
	value string
}

func NewDescription(raw string) (Description, error) {
	if utf8.RuneCountInString(raw) > MaxDescriptionLength {
		return Description{}, &ValidationError{Message: "description must be at most 2000 characters"}
	}
	return Description{value: raw}, nil
}

func (d Description) String() string { return d.value }
