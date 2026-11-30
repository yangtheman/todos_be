// HTTP interface: routes node:http requests to the application service,
// checks JSON field types, and maps domain errors to status codes.
import { createServer, type IncomingMessage, type Server, type ServerResponse } from 'node:http';
import type { TodoApplicationService, TodoChanges, TodoView } from '../application/todo_application_service.ts';
import { InvalidTodo, TodoNotFound } from '../domain/errors.ts';

type Response = { status: number; body?: unknown };

class BadRequest extends Error {}

export function createHttpServer(service: TodoApplicationService): Server {
  return createServer(async (req, res) => {
    try {
      send(res, await route(service, req.method ?? 'GET', pathOf(req), await readBody(req)));
    } catch (err) {
      send(res, toErrorResponse(err));
    }
  });
}

async function route(service: TodoApplicationService, method: string, path: string, body: string): Promise<Response> {
  if (path === '/todos') {
    if (method === 'GET') return { status: 200, body: (await service.listTodos()).map(toJson) };
    if (method === 'POST') {
      const input = parseObject(body);
      const title = field(input, 'title', 'string');
      if (title === undefined) throw new BadRequest('title is required');
      const description = field(input, 'description', 'string');
      return { status: 201, body: toJson(await service.createTodo(title, description)) };
    }
    return methodNotAllowed;
  }
  const match = /^\/todos\/([^/]+)$/.exec(path);
  if (match) {
    const id = parseId(match[1]!);
    if (method === 'GET') return { status: 200, body: toJson(await service.getTodo(id)) };
    if (method === 'PATCH') return { status: 200, body: toJson(await service.updateTodo(id, parseChanges(body))) };
    if (method === 'DELETE') {
      await service.deleteTodo(id);
      return { status: 204 };
    }
    return methodNotAllowed;
  }
  return { status: 404, body: { error: 'not found' } };
}

const methodNotAllowed: Response = { status: 405, body: { error: 'method not allowed' } };

function toErrorResponse(err: unknown): Response {
  if (err instanceof BadRequest || err instanceof InvalidTodo) {
    return { status: 400, body: { error: err.message } };
  }
  if (err instanceof TodoNotFound) return { status: 404, body: { error: err.message } };
  console.error(err);
  return { status: 500, body: { error: 'internal server error' } };
}

function parseId(raw: string): number {
  if (!/^[0-9]+$/.test(raw)) throw new BadRequest('id must be a positive integer');
  return Number(raw); // TodoId rejects 0 and unsafe integers
}

function parseChanges(raw: string): TodoChanges {
  const input = parseObject(raw);
  const changes: TodoChanges = {};
  const title = field(input, 'title', 'string');
  const description = field(input, 'description', 'string');
  const completed = field(input, 'completed', 'boolean');
  if (title !== undefined) changes.title = title;
  if (description !== undefined) changes.description = description;
  if (completed !== undefined) changes.completed = completed;
  return changes;
}

function parseObject(raw: string): Record<string, unknown> {
  let value: unknown;
  try {
    value = JSON.parse(raw);
  } catch {
    throw new BadRequest('malformed JSON');
  }
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    throw new BadRequest('body must be a JSON object');
  }
  return value as Record<string, unknown>;
}

type FieldTypes = { string: string; boolean: boolean };

function field<K extends keyof FieldTypes>(
  input: Record<string, unknown>,
  name: string,
  type: K,
): FieldTypes[K] | undefined {
  const value = input[name];
  if (value === undefined) return undefined;
  if (typeof value !== type) throw new BadRequest(`${name} must be a ${type}`);
  return value as FieldTypes[K];
}

function toJson(todo: TodoView) {
  return {
    id: todo.id,
    title: todo.title,
    description: todo.description,
    completed: todo.completed,
    created_at: todo.createdAt.toISOString(),
    updated_at: todo.updatedAt.toISOString(),
  };
}

function pathOf(req: IncomingMessage): string {
  return new URL(req.url ?? '/', 'http://localhost').pathname.replace(/\/+$/, '') || '/';
}

async function readBody(req: IncomingMessage): Promise<string> {
  const chunks: Buffer[] = [];
  for await (const chunk of req) chunks.push(chunk as Buffer);
  return Buffer.concat(chunks).toString('utf8');
}

function send(res: ServerResponse, { status, body }: Response): void {
  if (body === undefined) {
    res.writeHead(status).end();
    return;
  }
  res.writeHead(status, { 'content-type': 'application/json' }).end(JSON.stringify(body));
}
