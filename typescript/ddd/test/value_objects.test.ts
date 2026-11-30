import { test } from 'node:test';
import assert from 'node:assert/strict';
import { InvalidTodo } from '../src/todo/domain/errors.ts';
import { Description, Title, TodoId } from '../src/todo/domain/value_objects.ts';

test('Title trims and enforces 1-200 characters', () => {
  assert.equal(new Title('  Buy milk  ').value, 'Buy milk');
  assert.equal(new Title('a'.repeat(200)).value.length, 200);
  assert.throws(() => new Title('   '), InvalidTodo);
  assert.throws(() => new Title('a'.repeat(201)), InvalidTodo);
});

test('Title compares by value', () => {
  assert.ok(new Title('x').equals(new Title(' x ')));
  assert.ok(!new Title('x').equals(new Title('y')));
});

test('Description allows empty and rejects over 2000 characters', () => {
  assert.equal(new Description('').value, '');
  assert.throws(() => new Description('d'.repeat(2001)), InvalidTodo);
});

test('TodoId must be a positive safe integer', () => {
  assert.equal(new TodoId(1).value, 1);
  assert.throws(() => new TodoId(0), InvalidTodo);
  assert.throws(() => new TodoId(1.5), InvalidTodo);
  assert.throws(() => new TodoId(2 ** 53), InvalidTodo);
});
