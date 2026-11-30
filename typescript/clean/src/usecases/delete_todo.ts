import type { TodoRepository } from './todo_repository.ts';
import { NotFoundError } from './dto.ts';

export class DeleteTodo {
  #repo: TodoRepository;

  constructor(repo: TodoRepository) {
    this.#repo = repo;
  }

  async execute(id: number): Promise<void> {
    if (!(await this.#repo.delete(id))) throw new NotFoundError(id);
  }
}
