import type { TodoRepository } from './todo_repository.ts';
import { NotFoundError, toOutput, type TodoOutput, type UpdateTodoInput } from './dto.ts';

export class UpdateTodo {
  #repo: TodoRepository;

  constructor(repo: TodoRepository) {
    this.#repo = repo;
  }

  async execute(input: UpdateTodoInput): Promise<TodoOutput> {
    const todo = await this.#repo.findById(input.id);
    if (!todo) throw new NotFoundError(input.id);
    const { id: _id, ...changes } = input;
    todo.update(changes, new Date());
    await this.#repo.save(todo);
    return toOutput(todo);
  }
}
