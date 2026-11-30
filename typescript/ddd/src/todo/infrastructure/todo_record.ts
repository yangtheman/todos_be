// Shared by the SQLite and Redis repositories: the stored shape of a Todo and the
// mapping between it and the aggregate.
import { Todo } from '../domain/todo.ts';
import { Description, Title, TodoId } from '../domain/value_objects.ts';

// Same fields and names as the API resource and the SQLite columns.
export type TodoRecord = {
  id: number;
  title: string;
  description: string;
  completed: boolean;
  created_at: string;
  updated_at: string;
};

export function toRecord(todo: Todo): TodoRecord {
  return {
    id: todo.id.value,
    title: todo.title.value,
    description: todo.description.value,
    completed: todo.completed,
    created_at: todo.createdAt.toISOString(),
    updated_at: todo.updatedAt.toISOString(),
  };
}

// Todo.reconstitute rebuilds the aggregate without recording events: loading a stored
// todo is not something that happened in the domain.
export function fromRecord(record: TodoRecord): Todo {
  return Todo.reconstitute(
    new TodoId(record.id),
    new Title(record.title),
    new Description(record.description),
    record.completed,
    new Date(record.created_at),
    new Date(record.updated_at),
  );
}
