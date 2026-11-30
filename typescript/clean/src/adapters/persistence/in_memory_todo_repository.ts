// Adapter: implements the TodoRepository port with a Map. Data resets on restart.
import type { Todo } from '../../entities/todo.ts';
import type { TodoRepository } from '../../usecases/todo_repository.ts';

export class InMemoryTodoRepository implements TodoRepository {
  #todos = new Map<number, Todo>();
  #lastId = 0;

  async nextId(): Promise<number> {
    this.#lastId += 1;
    return this.#lastId;
  }

  async findAll(): Promise<Todo[]> {
    return [...this.#todos.values()].sort((a, b) => a.id - b.id);
  }

  async findById(id: number): Promise<Todo | undefined> {
    return this.#todos.get(id);
  }

  async save(todo: Todo): Promise<void> {
    this.#todos.set(todo.id, todo);
  }

  async delete(id: number): Promise<boolean> {
    return this.#todos.delete(id);
  }
}
