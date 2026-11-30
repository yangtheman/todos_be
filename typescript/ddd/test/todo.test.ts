import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Todo } from '../src/todo/domain/todo.ts';
import { Description, Title, TodoId } from '../src/todo/domain/value_objects.ts';

const now = new Date('2026-11-26T10:00:00Z');
const later = new Date('2026-11-26T11:00:00Z');

function newTodo(): Todo {
  return Todo.create(new TodoId(1), new Title('Buy milk'), new Description(''), now);
}

test('create records TodoCreated and starts open', () => {
  const todo = newTodo();
  assert.equal(todo.completed, false);
  assert.deepEqual(todo.pullEvents(), [
    { type: 'TodoCreated', todoId: 1, title: 'Buy milk', occurredAt: now },
  ]);
  assert.deepEqual(todo.pullEvents(), [], 'events are handed out once');
});

test('complete and reopen record events and are idempotent', () => {
  const todo = newTodo();
  todo.pullEvents();
  todo.complete(later);
  todo.complete(later);
  assert.equal(todo.completed, true);
  assert.deepEqual(todo.updatedAt, later);
  todo.reopen(later);
  assert.equal(todo.completed, false);
  assert.deepEqual(
    todo.pullEvents().map((e) => e.type),
    ['TodoCompleted', 'TodoReopened'],
  );
});

test('rename records TodoRenamed only when the title changes', () => {
  const todo = newTodo();
  todo.pullEvents();
  todo.rename(new Title('Buy milk'), later);
  assert.deepEqual(todo.updatedAt, now);
  todo.rename(new Title('Buy oat milk'), later);
  assert.equal(todo.title.value, 'Buy oat milk');
  assert.deepEqual(todo.pullEvents(), [
    { type: 'TodoRenamed', todoId: 1, title: 'Buy oat milk', occurredAt: later },
  ]);
});

test('state is not writable from outside', () => {
  const todo = newTodo();
  assert.throws(() => {
    (todo as unknown as { completed: boolean }).completed = true;
  }, TypeError);
  assert.equal(todo.completed, false);
});
