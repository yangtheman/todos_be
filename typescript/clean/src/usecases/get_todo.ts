import type { TodoRepository } from './todo_repository.ts';
import { NotFoundError, toOutput, type TodoOutput } from './dto.ts';

export class GetTodo {
  #repo: TodoRepository;

  constructor(repo: TodoRepository) {
    this.#repo = repo;
  }

  async execute(id: number): Promise<TodoOutput> {
    const todo = await this.#repo.findById(id);
    if (!todo) throw new NotFoundError(id);
    return toOutput(todo);
  }
}
