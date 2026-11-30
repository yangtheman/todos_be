import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Todo, ValidationError } from '../src/entities/todo.ts';

const now = new Date('2026-11-26T10:00:00Z');
const later = new Date('2026-11-26T11:00:00Z');
const idOne = () => 1;

test('create trims the title and starts not completed', () => {
  const todo = Todo.create(idOne, '  Buy milk  ', '', now);
  assert.equal(todo.id, 1);
  assert.equal(todo.title, 'Buy milk');
  assert.equal(todo.completed, false);
  assert.deepEqual(todo.createdAt, now);
  assert.deepEqual(todo.updatedAt, now);
});

test('create rejects blank and too-long titles without drawing an id', () => {
  let drawn = 0;
  const nextId = () => ++drawn;
  assert.throws(() => Todo.create(nextId, '   ', '', now), ValidationError);
  assert.throws(() => Todo.create(nextId, 'a'.repeat(201), '', now), ValidationError);
  assert.equal(drawn, 0);
  assert.equal(Todo.create(nextId, 'a'.repeat(200), '', now).title.length, 200);
});

test('create rejects a description over 2000 characters', () => {
  assert.throws(() => Todo.create(idOne, 'ok', 'd'.repeat(2001), now), ValidationError);
});

test('update applies only the given fields and bumps updatedAt', () => {
  const todo = Todo.create(idOne, 'Buy milk', '2% please', now);
  todo.update({ completed: true }, later);
  assert.equal(todo.completed, true);
  assert.equal(todo.title, 'Buy milk');
  assert.equal(todo.description, '2% please');
  assert.deepEqual(todo.updatedAt, later);
});

test('update with an invalid field changes nothing', () => {
  const todo = Todo.create(idOne, 'Buy milk', '', now);
  assert.throws(() => todo.update({ title: '', completed: true }, later), ValidationError);
  assert.equal(todo.title, 'Buy milk');
  assert.equal(todo.completed, false);
  assert.deepEqual(todo.updatedAt, now);
});
