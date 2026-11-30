// Repository implementation backed by Redis through node-redis.
// Key layout (API.md): <prefix>next_id counter, <prefix>todo:<id> JSON, <prefix>ids sorted set.
// The client is created and connected in main.ts; this file only imports types from 'redis'.
import type { createClient } from 'redis';
import type { Todo } from '../domain/todo.ts';
import type { TodoRepository } from '../domain/todo_repository.ts';
import { TodoId } from '../domain/value_objects.ts';
import { fromRecord, toRecord, type TodoRecord } from './todo_record.ts';

export type RedisClient = ReturnType<typeof createClient>;

export class RedisTodoRepository implements TodoRepository {
  #client: RedisClient;
  #prefix: string;

  constructor(client: RedisClient, prefix: string) {
    this.#client = client;
    this.#prefix = prefix;
  }

  // INCR is atomic and the counter only grows, so ids are never reused across restarts.
  async nextId(): Promise<TodoId> {
    return new TodoId(await this.#client.incr(this.#key('next_id')));
  }

  async findById(id: TodoId): Promise<Todo | undefined> {
    const value = await this.#client.get(this.#todoKey(id.value));
    return value === null ? undefined : fromJson(value);
  }

  async findAll(): Promise<Todo[]> {
    const ids = await this.#client.zRange(this.#key('ids'), 0, -1);
    if (ids.length === 0) return [];
    const values = await this.#client.mGet(ids.map((id) => this.#todoKey(id)));
    return values.filter((v) => v !== null).map(fromJson);
  }

  // MULTI/EXEC writes the JSON and the index together.
  async save(todo: Todo): Promise<void> {
    const id = todo.id.value;
    await this.#client
      .multi()
      .set(this.#todoKey(id), JSON.stringify(toRecord(todo)))
      .zAdd(this.#key('ids'), { score: id, value: String(id) })
      .exec();
  }

  async delete(id: TodoId): Promise<void> {
    await this.#client.multi().del(this.#todoKey(id.value)).zRem(this.#key('ids'), String(id.value)).exec();
  }

  #key(name: string): string {
    return `${this.#prefix}${name}`;
  }

  #todoKey(id: number | string): string {
    return this.#key(`todo:${id}`);
  }
}

function fromJson(value: string): Todo {
  return fromRecord(JSON.parse(value) as TodoRecord);
}
