// Repository implementation backed by a Map. Data resets on restart.
import type { Todo } from '../domain/todo.ts';
import type { TodoRepository } from '../domain/todo_repository.ts';
import { TodoId } from '../domain/value_objects.ts';

export class InMemoryTodoRepository implements TodoRepository {
  #todos = new Map<number, Todo>();
  #lastId = 0;

  async nextId(): Promise<TodoId> {
    this.#lastId += 1;
    return new TodoId(this.#lastId);
  }

  async findById(id: TodoId): Promise<Todo | undefined> {
    return this.#todos.get(id.value);
  }

  async findAll(): Promise<Todo[]> {
    return [...this.#todos.values()].sort((a, b) => a.id.value - b.id.value);
  }

  async save(todo: Todo): Promise<void> {
    this.#todos.set(todo.id.value, todo);
  }

  async delete(id: TodoId): Promise<void> {
    this.#todos.delete(id.value);
  }
}
