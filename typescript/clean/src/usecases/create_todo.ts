import { Todo } from '../entities/todo.ts';
import type { TodoRepository } from './todo_repository.ts';
import { toOutput, type CreateTodoInput, type TodoOutput } from './dto.ts';

export class CreateTodo {
  #repo: TodoRepository;

  constructor(repo: TodoRepository) {
    this.#repo = repo;
  }

  async execute(input: CreateTodoInput): Promise<TodoOutput> {
    const now = new Date();
    // Todo.create takes a synchronous id source, but nextId() is now async. The first call
    // runs validation with a placeholder id so rejected input throws before a real id is drawn.
    Todo.create(() => 0, input.title, input.description, now);
    const id = await this.#repo.nextId();
    const todo = Todo.create(() => id, input.title, input.description, now);
    await this.#repo.save(todo);
    return toOutput(todo);
  }
}
