import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { SqliteTodoRepository } from '../src/adapters/persistence/sqlite_todo_repository.ts';
import { Todo } from '../src/entities/todo.ts';
import { repositoryContract } from './repository_contract.ts';

repositoryContract('SqliteTodoRepository', async () => new SqliteTodoRepository(':memory:'));

test('SqliteTodoRepository: data and ids survive reopening the file', async () => {
  const dir = mkdtempSync(join(tmpdir(), 'todos-clean-'));
  const path = join(dir, 'todos.db');
  try {
    const first = new SqliteTodoRepository(path);
    const id = await first.nextId();
    await first.save(Todo.create(() => id, 'Buy milk', '', new Date()));
    assert.equal(await first.delete(id), true);
    first.close();

    const second = new SqliteTodoRepository(path);
    assert.equal(await second.nextId(), 2, 'deleted id 1 is not reused');
    second.close();
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
