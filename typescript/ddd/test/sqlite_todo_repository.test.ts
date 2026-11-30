import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { Todo } from '../src/todo/domain/todo.ts';
import { Description, Title } from '../src/todo/domain/value_objects.ts';
import { SqliteTodoRepository } from '../src/todo/infrastructure/sqlite_todo_repository.ts';
import { repositoryContract } from './repository_contract.ts';

repositoryContract('SqliteTodoRepository', async () => new SqliteTodoRepository(':memory:'));

test('SqliteTodoRepository: data and ids survive reopening the file', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'todos-ddd-'));
  const path = join(dir, 'todos.db');
  try {
    const first = new SqliteTodoRepository(path);
    const id = await first.nextId();
    await first.save(Todo.create(id, new Title('Buy milk'), new Description('')));
    await first.delete(id);
    first.close();

    const second = new SqliteTodoRepository(path);
    assert.equal((await second.nextId()).value, 2, 'deleted id 1 is not reused');
    second.close();
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
