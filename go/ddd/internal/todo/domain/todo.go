package domain

import "time"

// Todo is the aggregate root. All fields are unexported, so other packages
// read state through getters and change it only through the behavior methods
// below. There are no setters.
type Todo struct {
	id          TodoID
	title       Title
	description Description
	completed   bool
	createdAt   time.Time
	updatedAt   time.Time
	events      []Event
}

// CreateTodo starts a new aggregate and records TodoCreated.
func CreateTodo(id TodoID, title Title, description Description, now time.Time) *Todo {
	t := &Todo{
		id:          id,
		title:       title,
		description: description,
		createdAt:   now,
		updatedAt:   now,
	}
	t.record(TodoCreated{TodoID: id, Title: title.String(), OccurredAt: now})
	return t
}

// RestoreTodo rebuilds an aggregate from stored state. Repositories outside
// this package need it because the fields are unexported. It records no event:
// loading a todo is not a change to it.
func RestoreTodo(id TodoID, title Title, description Description, completed bool, createdAt, updatedAt time.Time) *Todo {
	return &Todo{
		id:          id,
		title:       title,
		description: description,
		completed:   completed,
		createdAt:   createdAt,
		updatedAt:   updatedAt,
	}
}

// Methods with a pointer receiver (*Todo) change the aggregate in place.

func (t *Todo) Rename(title Title, now time.Time) {
	if title == t.title {
		return
	}
	old := t.title
	t.title = title
	t.updatedAt = now
	t.record(TodoRenamed{TodoID: t.id, OldTitle: old.String(), NewTitle: title.String(), OccurredAt: now})
}

// ChangeDescription has no event; ARCHITECTURE.md lists none for it.
func (t *Todo) ChangeDescription(description Description, now time.Time) {
	if description == t.description {
		return
	}
	t.description = description
	t.updatedAt = now
}

// Complete is idempotent: completing a completed todo records nothing.
func (t *Todo) Complete(now time.Time) {
	if t.completed {
		return
	}
	t.completed = true
	t.updatedAt = now
	t.record(TodoCompleted{TodoID: t.id, OccurredAt: now})
}

func (t *Todo) Reopen(now time.Time) {
	if !t.completed {
		return
	}
	t.completed = false
	t.updatedAt = now
	t.record(TodoReopened{TodoID: t.id, OccurredAt: now})
}

// Delete records TodoDeleted. The repository removes the aggregate.
func (t *Todo) Delete(now time.Time) {
	t.record(TodoDeleted{TodoID: t.id, OccurredAt: now})
}

// PullEvents returns recorded events and clears them, so each is published once.
func (t *Todo) PullEvents() []Event {
	events := t.events
	t.events = nil
	return events
}

func (t *Todo) record(e Event) { t.events = append(t.events, e) }

func (t *Todo) ID() TodoID               { return t.id }
func (t *Todo) Title() Title             { return t.title }
func (t *Todo) Description() Description { return t.description }
func (t *Todo) Completed() bool          { return t.completed }
func (t *Todo) CreatedAt() time.Time     { return t.createdAt }
func (t *Todo) UpdatedAt() time.Time     { return t.updatedAt }
