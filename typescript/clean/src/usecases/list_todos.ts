import type { TodoRepository } from './todo_repository.ts';
import { toOutput, type TodoOutput } from './dto.ts';

export class ListTodos {
  #repo: TodoRepository;

  constructor(repo: TodoRepository) {
    this.#repo = repo;
  }

  async execute(): Promise<TodoOutput[]> {
    return (await this.#repo.findAll()).map(toOutput);
  }
}
