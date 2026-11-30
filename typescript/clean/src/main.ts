// Composition root: the only file that knows every concrete type and wires them together.
// STORAGE picks the repository; adapters are loaded with import() so the SQLite and Redis
// code (and the redis package) only load when selected.
import { InMemoryTodoRepository } from './adapters/persistence/in_memory_todo_repository.ts';
import { TodoController } from './adapters/http/todo_controller.ts';
import { createHttpServer } from './frameworks/http_server.ts';
import { ListTodos } from './usecases/list_todos.ts';
import { GetTodo } from './usecases/get_todo.ts';
import { CreateTodo } from './usecases/create_todo.ts';
import { UpdateTodo } from './usecases/update_todo.ts';
import { DeleteTodo } from './usecases/delete_todo.ts';
import type { TodoRepository } from './usecases/todo_repository.ts';

const HOST = '127.0.0.1';
const port = Number(process.env.PORT ?? 8801);

async function createRepository(storage: string): Promise<TodoRepository> {
  switch (storage) {
    case 'memory':
      return new InMemoryTodoRepository();
    case 'sqlite': {
      const { SqliteTodoRepository } = await import('./adapters/persistence/sqlite_todo_repository.ts');
      return new SqliteTodoRepository(process.env.SQLITE_PATH ?? 'todos.db');
    }
    case 'redis': {
      const { createClient } = await import('redis');
      const { RedisTodoRepository } = await import('./adapters/persistence/redis_todo_repository.ts');
      const url = process.env.REDIS_URL ?? 'redis://localhost:6380';
      // Give up after 3 failed attempts so an unreachable Redis fails startup instead of hanging.
      const client = createClient({
        url,
        socket: { reconnectStrategy: (retries) => (retries >= 3 ? new Error(`cannot reach Redis at ${url}`) : 200) },
      });
      client.on('error', (err: Error & { code?: string }) => console.error('redis:', err.message || err.code));
      await client.connect();
      return new RedisTodoRepository(client, process.env.REDIS_PREFIX ?? 'todos:typescript:clean:');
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
  console.error(`todos (clean): ${(err as Error).message}`);
  process.exit(1);
}

const controller = new TodoController({
  listTodos: new ListTodos(repo),
  getTodo: new GetTodo(repo),
  createTodo: new CreateTodo(repo),
  updateTodo: new UpdateTodo(repo),
  deleteTodo: new DeleteTodo(repo),
});

createHttpServer(controller).listen(port, HOST, () => {
  console.log(`todos (clean, ${storage}) listening on http://${HOST}:${port}`);
});
