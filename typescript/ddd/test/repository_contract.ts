// Shared checks every TodoRepository implementation must pass. Each repository test file
// calls repositoryContract with a factory that returns an empty repository.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { Todo } from '../src/todo/domain/todo.ts';
import type { TodoRepository } from '../src/todo/domain/todo_repository.ts';
import { Description, Title, TodoId } from '../src/todo/domain/value_objects.ts';

const created = new Date('2026-11-26T10:00:00.000Z');
const updated = new Date('2026-11-26T11:00:00.000Z');

const newTodo = (id: number, title = `t${id}`, description = '') =>
  Todo.create(new TodoId(id), new Title(title), new Description(description), created);

export function repositoryContract(
  name: string,
  open: () => Promise<TodoRepository>,
  options: { skip?: string | false } = {},
): void {
  const t = (title: string, fn: (repo: TodoRepository) => Promise<void>) =>
    test(`${name}: ${title}`, { skip: options.skip ?? false }, async () => fn(await open()));

  t('nextId starts at 1 and increments', async (repo) => {
    assert.equal((await repo.nextId()).value, 1);
    assert.equal((await repo.nextId()).value, 2);
  });

  t('save then findById round-trips a completed todo', async (repo) => {
    const todo = newTodo(1, 'Buy milk', '2% please');
    todo.complete(updated);
    await repo.save(todo);
    const found = await repo.findById(new TodoId(1));
    assert.ok(found);
    assert.equal(found.id.value, 1);
    assert.equal(found.title.value, 'Buy milk');
    assert.equal(found.description.value, '2% please');
    assert.equal(found.completed, true);
    assert.deepEqual(found.createdAt, created);
    assert.deepEqual(found.updatedAt, updated);
    assert.deepEqual(found.pullEvents(), [], 'loading records no events');
  });

  t('save then findById round-trips an open, renamed todo', async (repo) => {
    const todo = newTodo(1, 'Buy milk');
    todo.rename(new Title('Buy oat milk'), updated);
    await repo.save(todo);
    const found = await repo.findById(new TodoId(1));
    assert.ok(found);
    assert.equal(found.title.value, 'Buy oat milk');
    assert.equal(found.completed, false);
    assert.deepEqual(found.updatedAt, updated);
    assert.deepEqual(found.pullEvents(), []);
  });

  t('findById returns undefined for a missing id', async (repo) => {
    assert.equal(await repo.findById(new TodoId(42)), undefined);
  });

  t('save overwrites an existing todo', async (repo) => {
    const todo = newTodo(1, 'Buy milk');
    await repo.save(todo);
    todo.rename(new Title('Buy oat milk'), updated);
    await repo.save(todo);
    assert.equal((await repo.findById(new TodoId(1)))?.title.value, 'Buy oat milk');
    assert.equal((await repo.findAll()).length, 1);
  });

  t('findAll returns todos sorted by id', async (repo) => {
    for (const id of [3, 1, 10, 2]) await repo.save(newTodo(id));
    assert.deepEqual((await repo.findAll()).map((todo) => todo.id.value), [1, 2, 3, 10]);
  });

  t('delete removes the todo', async (repo) => {
    await repo.save(newTodo(1));
    await repo.delete(new TodoId(1));
    assert.equal(await repo.findById(new TodoId(1)), undefined);
    assert.deepEqual(await repo.findAll(), []);
  });
}
