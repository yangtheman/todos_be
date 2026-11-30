// Aggregate root. State is held in #private fields and changes only through
// intention-revealing methods, each of which records a domain event.
import type { TodoEvent } from './events.ts';
import type { Description, Title, TodoId } from './value_objects.ts';

export class Todo {
  readonly #id: TodoId;
  #title: Title;
  #description: Description;
  #completed = false;
  readonly #createdAt: Date;
  #updatedAt: Date;
  #events: TodoEvent[] = [];

  private constructor(id: TodoId, title: Title, description: Description, now: Date) {
    this.#id = id;
    this.#title = title;
    this.#description = description;
    this.#createdAt = now;
    this.#updatedAt = now;
  }

  static create(id: TodoId, title: Title, description: Description, now = new Date()): Todo {
    const todo = new Todo(id, title, description, now);
    todo.#record({ type: 'TodoCreated', todoId: id.value, title: title.value, occurredAt: now });
    return todo;
  }

  // Rebuilds a stored todo. Loading is not a domain change, so no event is recorded.
  // Repositories use this; application code uses create().
  static reconstitute(
    id: TodoId,
    title: Title,
    description: Description,
    completed: boolean,
    createdAt: Date,
    updatedAt: Date,
  ): Todo {
    const todo = new Todo(id, title, description, createdAt);
    todo.#completed = completed;
    todo.#updatedAt = updatedAt;
    return todo;
  }

  rename(title: Title, now = new Date()): void {
    if (this.#title.equals(title)) return;
    this.#title = title;
    this.#touch(now);
    this.#record({ type: 'TodoRenamed', todoId: this.#id.value, title: title.value, occurredAt: now });
  }

  // ARCHITECTURE.md lists no event for this change, so none is recorded.
  changeDescription(description: Description, now = new Date()): void {
    if (this.#description.equals(description)) return;
    this.#description = description;
    this.#touch(now);
  }

  complete(now = new Date()): void {
    if (this.#completed) return;
    this.#completed = true;
    this.#touch(now);
    this.#record({ type: 'TodoCompleted', todoId: this.#id.value, occurredAt: now });
  }

  reopen(now = new Date()): void {
    if (!this.#completed) return;
    this.#completed = false;
    this.#touch(now);
    this.#record({ type: 'TodoReopened', todoId: this.#id.value, occurredAt: now });
  }

  delete(now = new Date()): void {
    this.#record({ type: 'TodoDeleted', todoId: this.#id.value, occurredAt: now });
  }

  // Hands recorded events to the caller and clears them, so each is published once.
  pullEvents(): TodoEvent[] {
    const events = this.#events;
    this.#events = [];
    return events;
  }

  get id(): TodoId {
    return this.#id;
  }
  get title(): Title {
    return this.#title;
  }
  get description(): Description {
    return this.#description;
  }
  get completed(): boolean {
    return this.#completed;
  }
  get createdAt(): Date {
    return this.#createdAt;
  }
  get updatedAt(): Date {
    return this.#updatedAt;
  }

  #touch(now: Date): void {
    this.#updatedAt = now;
  }

  #record(event: TodoEvent): void {
    this.#events.push(event);
  }
}
