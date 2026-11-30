import { test } from 'node:test';
import assert from 'node:assert/strict';
import { TodoApplicationService } from '../src/todo/application/todo_application_service.ts';
import type { EventPublisher } from '../src/todo/application/event_publisher.ts';
import type { TodoEvent } from '../src/todo/domain/events.ts';
import { InvalidTodo, TodoNotFound } from '../src/todo/domain/errors.ts';
import { InMemoryTodoRepository } from '../src/todo/infrastructure/in_memory_todo_repository.ts';

class RecordingPublisher implements EventPublisher {
  published: TodoEvent[] = [];
  publish(events: TodoEvent[]): void {
    this.published.push(...events);
  }
}

function setup() {
  const publisher = new RecordingPublisher();
  const service = new TodoApplicationService(new InMemoryTodoRepository(), publisher);
  return { service, publisher };
}

test('updateTodo translates a patch into domain verbs and publishes their events', async () => {
  const { service, publisher } = setup();
  const { id } = await service.createTodo('Buy milk', '2% please');
  const view = await service.updateTodo(id, { title: 'Buy oat milk', completed: true });
  assert.equal(view.title, 'Buy oat milk');
  assert.equal(view.description, '2% please');
  assert.equal(view.completed, true);
  assert.deepEqual(
    publisher.published.map((e) => e.type),
    ['TodoCreated', 'TodoRenamed', 'TodoCompleted'],
  );
});

test('updateTodo with an invalid title changes nothing and publishes nothing', async () => {
  const { service, publisher } = setup();
  const { id } = await service.createTodo('Buy milk');
  publisher.published = [];
  await assert.rejects(service.updateTodo(id, { title: '', completed: true }), InvalidTodo);
  assert.equal((await service.getTodo(id)).completed, false);
  assert.deepEqual(publisher.published, []);
});

test('rejected creates do not consume ids', async () => {
  const { service } = setup();
  await assert.rejects(service.createTodo('  '), InvalidTodo);
  assert.equal((await service.createTodo('First')).id, 1);
});

test('deleteTodo publishes TodoDeleted and later lookups fail', async () => {
  const { service, publisher } = setup();
  const { id } = await service.createTodo('Buy milk');
  await service.deleteTodo(id);
  assert.equal(publisher.published.at(-1)?.type, 'TodoDeleted');
  await assert.rejects(service.getTodo(id), TodoNotFound);
  await assert.rejects(service.deleteTodo(id), TodoNotFound);
});
