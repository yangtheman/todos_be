// Adapter: translates HTTP input (path id, raw body) into use-case DTOs and
// use-case results or errors into status codes and JSON bodies.
import { ValidationError } from '../../entities/todo.ts';
import { NotFoundError, type UpdateTodoInput } from '../../usecases/dto.ts';
import type { ListTodos } from '../../usecases/list_todos.ts';
import type { GetTodo } from '../../usecases/get_todo.ts';
import type { CreateTodo } from '../../usecases/create_todo.ts';
import type { UpdateTodo } from '../../usecases/update_todo.ts';
import type { DeleteTodo } from '../../usecases/delete_todo.ts';
import { presentTodo } from './todo_presenter.ts';

export type HttpResponse = { status: number; body?: unknown };

export type TodoUseCases = {
  listTodos: ListTodos;
  getTodo: GetTodo;
  createTodo: CreateTodo;
  updateTodo: UpdateTodo;
  deleteTodo: DeleteTodo;
};

class BadRequestError extends Error {}

export class TodoController {
  #useCases: TodoUseCases;

  constructor(useCases: TodoUseCases) {
    this.#useCases = useCases;
  }

  async list(): Promise<HttpResponse> {
    return { status: 200, body: (await this.#useCases.listTodos.execute()).map(presentTodo) };
  }

  get(rawId: string): Promise<HttpResponse> {
    return handle(async () => ({
      status: 200,
      body: presentTodo(await this.#useCases.getTodo.execute(parseId(rawId))),
    }));
  }

  create(rawBody: string): Promise<HttpResponse> {
    return handle(async () => {
      const body = parseObject(rawBody);
      const title = optionalField(body, 'title', 'string');
      if (title === undefined) throw new BadRequestError('title is required');
      const description = optionalField(body, 'description', 'string') ?? '';
      return { status: 201, body: presentTodo(await this.#useCases.createTodo.execute({ title, description })) };
    });
  }

  update(rawId: string, rawBody: string): Promise<HttpResponse> {
    return handle(async () => {
      const id = parseId(rawId);
      const body = parseObject(rawBody);
      const input: UpdateTodoInput = { id };
      const title = optionalField(body, 'title', 'string');
      const description = optionalField(body, 'description', 'string');
      const completed = optionalField(body, 'completed', 'boolean');
      if (title !== undefined) input.title = title;
      if (description !== undefined) input.description = description;
      if (completed !== undefined) input.completed = completed;
      return { status: 200, body: presentTodo(await this.#useCases.updateTodo.execute(input)) };
    });
  }

  delete(rawId: string): Promise<HttpResponse> {
    return handle(async () => {
      await this.#useCases.deleteTodo.execute(parseId(rawId));
      return { status: 204 };
    });
  }
}

async function handle(fn: () => Promise<HttpResponse>): Promise<HttpResponse> {
  try {
    return await fn();
  } catch (err) {
    if (err instanceof BadRequestError || err instanceof ValidationError) {
      return { status: 400, body: { error: err.message } };
    }
    if (err instanceof NotFoundError) return { status: 404, body: { error: err.message } };
    throw err;
  }
}

function parseId(raw: string): number {
  const id = Number(raw);
  if (!/^[1-9][0-9]*$/.test(raw) || !Number.isSafeInteger(id)) {
    throw new BadRequestError('id must be a positive integer');
  }
  return id;
}

function parseObject(raw: string): Record<string, unknown> {
  let value: unknown;
  try {
    value = JSON.parse(raw);
  } catch {
    throw new BadRequestError('malformed JSON');
  }
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    throw new BadRequestError('body must be a JSON object');
  }
  return value as Record<string, unknown>;
}

type FieldTypes = { string: string; boolean: boolean };

function optionalField<K extends keyof FieldTypes>(
  body: Record<string, unknown>,
  name: string,
  type: K,
): FieldTypes[K] | undefined {
  const value = body[name];
  if (value === undefined) return undefined;
  if (typeof value !== type) throw new BadRequestError(`${name} must be a ${type}`);
  return value as FieldTypes[K];
}
