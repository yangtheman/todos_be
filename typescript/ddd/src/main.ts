// Entry point: wires infrastructure to the application service and starts the server.
// STORAGE picks the repository; adapters are loaded with import() so the SQLite and Redis
// code (and the redis package) only load when selected.
import { TodoApplicationService } from './todo/application/todo_application_service.ts';
import type { TodoRepository } from './todo/domain/todo_repository.ts';
import { createHttpServer } from './todo/infrastructure/http_server.ts';
import { InMemoryTodoRepository } from './todo/infrastructure/in_memory_todo_repository.ts';
import { LoggingEventPublisher } from './todo/infrastructure/logging_event_publisher.ts';

const HOST = '127.0.0.1';
const port = Number(process.env.PORT ?? 8802);

async function createRepository(storage: string): Promise<TodoRepository> {
  switch (storage) {
    case 'memory':
      return new InMemoryTodoRepository();
    case 'sqlite': {
      const { SqliteTodoRepository } = await import('./todo/infrastructure/sqlite_todo_repository.ts');
      return new SqliteTodoRepository(process.env.SQLITE_PATH ?? 'todos.db');
    }
    case 'redis': {
      const { createClient } = await import('redis');
      const { RedisTodoRepository } = await import('./todo/infrastructure/redis_todo_repository.ts');
      const url = process.env.REDIS_URL ?? 'redis://localhost:6380';
      // Give up after 3 failed attempts so an unreachable Redis fails startup instead of hanging.
      const client = createClient({
        url,
        socket: { reconnectStrategy: (retries) => (retries >= 3 ? new Error(`cannot reach Redis at ${url}`) : 200) },
      });
      client.on('error', (err: Error & { code?: string }) => console.error('redis:', err.message || err.code));
      await client.connect();
      return new RedisTodoRepository(client, process.env.REDIS_PREFIX ?? 'todos:typescript:ddd:');
    }
    default:
      throw new Error(`unknown STORAGE "${storage}"; expected memory, sqlite, or redis`);
  }
}

const storage = process.env.STORAGE ?? 'memory';
let repo: TodoRepository;
try {
  repo = await createRepository(storage);
} catch (err) {
  console.error(`todos (ddd): ${(err as Error).message}`);
  process.exit(1);
}

const service = new TodoApplicationService(repo, new LoggingEventPublisher());

createHttpServer(service).listen(port, HOST, () => {
  console.log(`todos (ddd, ${storage}) listening on http://${HOST}:${port}`);
});
