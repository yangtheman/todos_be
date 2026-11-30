// Frameworks & drivers: node:http server. Reads the request, routes it to the
// controller, and writes the controller's response as JSON.
import { createServer, type IncomingMessage, type Server, type ServerResponse } from 'node:http';
import type { HttpResponse, TodoController } from '../adapters/http/todo_controller.ts';

export function createHttpServer(controller: TodoController): Server {
  return createServer(async (req, res) => {
    try {
      send(res, await route(controller, req.method ?? 'GET', pathOf(req), await readBody(req)));
    } catch (err) {
      console.error(err);
      send(res, { status: 500, body: { error: 'internal server error' } });
    }
  });
}

async function route(controller: TodoController, method: string, path: string, body: string): Promise<HttpResponse> {
  if (path === '/todos') {
    if (method === 'GET') return controller.list();
    if (method === 'POST') return controller.create(body);
    return methodNotAllowed;
  }
  const match = /^\/todos\/([^/]+)$/.exec(path);
  if (match) {
    const id = match[1]!;
    if (method === 'GET') return controller.get(id);
    if (method === 'PATCH') return controller.update(id, body);
    if (method === 'DELETE') return controller.delete(id);
    return methodNotAllowed;
  }
  return { status: 404, body: { error: 'not found' } };
}

const methodNotAllowed: HttpResponse = { status: 405, body: { error: 'method not allowed' } };

function pathOf(req: IncomingMessage): string {
  return new URL(req.url ?? '/', 'http://localhost').pathname.replace(/\/+$/, '') || '/';
}

async function readBody(req: IncomingMessage): Promise<string> {
  const chunks: Buffer[] = [];
  for await (const chunk of req) chunks.push(chunk as Buffer);
  return Buffer.concat(chunks).toString('utf8');
}

function send(res: ServerResponse, { status, body }: HttpResponse): void {
  if (body === undefined) {
    res.writeHead(status).end();
    return;
  }
  res.writeHead(status, { 'content-type': 'application/json' }).end(JSON.stringify(body));
}
