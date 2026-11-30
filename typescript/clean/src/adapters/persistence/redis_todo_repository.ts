// Adapter: implements the TodoRepository port with Redis through node-redis.
// Key layout (API.md): <prefix>next_id counter, <prefix>todo:<id> JSON, <prefix>ids sorted set.
// The client is created and connected in main.ts; this file only imports types from 'redis'.
import type { createClient } from 'redis';
import { Todo } from '../../entities/todo.ts';
import type { TodoRepository } from '../../usecases/todo_repository.ts';

export type RedisClient = ReturnType<typeof createClient>;

// Same shape as the API resource.
type TodoJson = {
  id: number;
  title: string;
  description: string;
  completed: boolean;
  created_at: string;
  updated_at: string;
};

export class RedisTodoRepository implements TodoRepository {
  #client: RedisClient;
  #prefix: string;

  constructor(client: RedisClient, prefix: string) {
    this.#client = client;
    this.#prefix = prefix;
  }

  // INCR is atomic and the counter only grows, so ids are never reused across restarts.
  nextId(): Promise<number> {
    return this.#client.incr(this.#key('next_id'));
  }

  async findAll(): Promise<Todo[]> {
    const ids = await this.#client.zRange(this.#key('ids'), 0, -1);
    if (ids.length === 0) return [];
    const values = await this.#client.mGet(ids.map((id) => this.#todoKey(id)));
    return values.filter((v) => v !== null).map(fromJson);
  }

  async findById(id: number): Promise<Todo | undefined> {
    const value = await this.#client.get(this.#todoKey(id));
    return value === null ? undefined : fromJson(value);
  }

  // MULTI/EXEC writes the JSON and the index together.
  async save(todo: Todo): Promise<void> {
    await this.#client
      .multi()
      .set(this.#todoKey(todo.id), toJson(todo))
      .zAdd(this.#key('ids'), { score: todo.id, value: String(todo.id) })
      .exec();
  }

  async delete(id: number): Promise<boolean> {
    const [deleted] = await this.#client
      .multi()
      .del(this.#todoKey(id))
      .zRem(this.#key('ids'), String(id))
      .exec();
    return Number(deleted) > 0;
  }

  #key(name: string): string {
    return `${this.#prefix}${name}`;
  }

  #todoKey(id: number | string): string {
    return this.#key(`todo:${id}`);
  }
}

function toJson(todo: Todo): string {
  const json: TodoJson = {
    id: todo.id,
    title: todo.title,
    description: todo.description,
    completed: todo.completed,
    created_at: todo.createdAt.toISOString(),
    updated_at: todo.updatedAt.toISOString(),
  };
  return JSON.stringify(json);
}

// Rebuilds the entity through its public API, as the SQLite adapter does.
function fromJson(value: string): Todo {
  const json = JSON.parse(value) as TodoJson;
  const todo = Todo.create(() => json.id, json.title, json.description, new Date(json.created_at));
  todo.update({ completed: json.completed }, new Date(json.updated_at));
  return todo;
}
