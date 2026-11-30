// Shared checks every TodoRepository adapter must pass. Each adapter test file calls
// repositoryContract with a factory that returns an empty repository.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Todo } from '../src/entities/todo.ts';
import type { TodoRepository } from '../src/usecases/todo_repository.ts';

const created = new Date('2026-11-26T10:00:00.000Z');
const updated = new Date('2026-11-26T11:00:00.000Z');

export function repositoryContract(
  name: string,
  open: () => Promise<TodoRepository>,
  options: { skip?: string | false } = {},
): void {
  const t = (title: string, fn: (repo: TodoRepository) => Promise<void>) =>
    test(`${name}: ${title}`, { skip: options.skip ?? false }, async () => fn(await open()));

  t('nextId starts at 1 and increments', async (repo) => {
    assert.equal(await repo.nextId(), 1);
    assert.equal(await repo.nextId(), 2);
  });

  t('save then findById round-trips every field', async (repo) => {
    const todo = Todo.create(() => 1, 'Buy milk', '2% please', created);
    todo.update({ completed: true }, updated);
    await repo.save(todo);
    const found = await repo.findById(1);
    assert.ok(found);
    assert.equal(found.id, 1);
    assert.equal(found.title, 'Buy milk');
    assert.equal(found.description, '2% please');
    assert.equal(found.completed, true);
    assert.deepEqual(found.createdAt, created);
    assert.deepEqual(found.updatedAt, updated);
  });

  t('findById returns undefined for a missing id', async (repo) => {
    assert.equal(await repo.findById(42), undefined);
  });

  t('save overwrites an existing todo', async (repo) => {
    const todo = Todo.create(() => 1, 'Buy milk', '', created);
    await repo.save(todo);
    todo.update({ title: 'Buy oat milk' }, updated);
    await repo.save(todo);
    assert.equal((await repo.findById(1))?.title, 'Buy oat milk');
    assert.equal((await repo.findAll()).length, 1);
  });

  t('findAll returns todos sorted by id', async (repo) => {
    for (const id of [3, 1, 10, 2]) await repo.save(Todo.create(() => id, `t${id}`, '', created));
    assert.deepEqual((await repo.findAll()).map((todo) => todo.id), [1, 2, 3, 10]);
  });

  t('delete reports whether a todo was removed', async (repo) => {
    await repo.save(Todo.create(() => 1, 'Buy milk', '', created));
    assert.equal(await repo.delete(1), true);
    assert.equal(await repo.findById(1), undefined);
    assert.deepEqual(await repo.findAll(), []);
    assert.equal(await repo.delete(1), false);
  });
}
