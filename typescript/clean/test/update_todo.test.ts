import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ValidationError } from '../src/entities/todo.ts';
import { NotFoundError } from '../src/usecases/dto.ts';
import { CreateTodo } from '../src/usecases/create_todo.ts';
import { UpdateTodo } from '../src/usecases/update_todo.ts';
import { InMemoryTodoRepository } from '../src/adapters/persistence/in_memory_todo_repository.ts';

async function setup() {
  const repo = new InMemoryTodoRepository();
  const created = await new CreateTodo(repo).execute({ title: 'Buy milk', description: '2% please' });
  return { repo, updateTodo: new UpdateTodo(repo), id: created.id };
}

test('UpdateTodo applies a partial patch and persists it', async () => {
  const { repo, updateTodo, id } = await setup();
  const out = await updateTodo.execute({ id, title: 'Buy oat milk', completed: true });
  assert.equal(out.title, 'Buy oat milk');
  assert.equal(out.description, '2% please');
  assert.equal(out.completed, true);
  assert.equal((await repo.findById(id))?.completed, true);
});

test('UpdateTodo throws NotFoundError for an unknown id', async () => {
  const { updateTodo } = await setup();
  await assert.rejects(updateTodo.execute({ id: 999, completed: true }), NotFoundError);
});

test('UpdateTodo surfaces entity validation errors', async () => {
  const { updateTodo, id } = await setup();
  await assert.rejects(updateTodo.execute({ id, title: '  ' }), ValidationError);
});
