package domain

import "time"

// Event is a fact the aggregate records when its state changes. Each event
// type below satisfies this interface by having an EventName method.
type Event interface {
	EventName() string
}

type TodoCreated struct {
	TodoID     TodoID
	Title      string
	OccurredAt time.Time
}

type TodoRenamed struct {
	TodoID     TodoID
	OldTitle   string
	NewTitle   string
	OccurredAt time.Time
}

type TodoCompleted struct {
	TodoID     TodoID
	OccurredAt time.Time
}

type TodoReopened struct {
	TodoID     TodoID
	OccurredAt time.Time
}

type TodoDeleted struct {
	TodoID     TodoID
	OccurredAt time.Time
}

func (TodoCreated) EventName() string   { return "TodoCreated" }
func (TodoRenamed) EventName() string   { return "TodoRenamed" }
func (TodoCompleted) EventName() string { return "TodoCompleted" }
func (TodoReopened) EventName() string  { return "TodoReopened" }
func (TodoDeleted) EventName() string   { return "TodoDeleted" }
