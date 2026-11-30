// Adapter: turns a use-case output DTO into the JSON shape defined in API.md.
import type { TodoOutput } from '../../usecases/dto.ts';

export type TodoJson = {
  id: number;
  title: string;
  description: string;
  completed: boolean;
  created_at: string;
  updated_at: string;
};

export function presentTodo(todo: TodoOutput): TodoJson {
  return {
    id: todo.id,
    title: todo.title,
    description: todo.description,
    completed: todo.completed,
    created_at: todo.createdAt.toISOString(),
    updated_at: todo.updatedAt.toISOString(),
  };
}
