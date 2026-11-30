// Plain data crossing the use-case boundary, plus the use-case-level NotFoundError.
import type { Todo } from '../entities/todo.ts';

export type CreateTodoInput = { title: string; description: string };

export type UpdateTodoInput = {
  id: number;
  title?: string;
  description?: string;
  completed?: boolean;
};

export type TodoOutput = {
  id: number;
  title: string;
  description: string;
  completed: boolean;
  createdAt: Date;
  updatedAt: Date;
};

export class NotFoundError extends Error {
  override name = 'NotFoundError';
  constructor(id: number) {
    super(`todo ${id} not found`);
  }
}

export function toOutput(todo: Todo): TodoOutput {
  return {
    id: todo.id,
    title: todo.title,
    description: todo.description,
    completed: todo.completed,
    createdAt: todo.createdAt,
    updatedAt: todo.updatedAt,
  };
}
