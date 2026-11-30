import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ValidationError } from '../src/entities/todo.ts';
import { CreateTodo } from '../src/usecases/create_todo.ts';
import { InMemoryTodoRepository } from '../src/adapters/persistence/in_memory_todo_repository.ts';

test('CreateTodo rejects invalid input without drawing an id', async () => {
  const createTodo = new CreateTodo(new InMemoryTodoRepository());
  await assert.rejects(createTodo.execute({ title: ' ', description: '' }), ValidationError);
  const created = await createTodo.execute({ title: 'First', description: '' });
  assert.equal(created.id, 1);
});
