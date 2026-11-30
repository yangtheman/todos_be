// Repository interface, owned by the domain. Works in whole aggregates.
// Methods return Promises so implementations backed by network or disk I/O (Redis) can
// satisfy it and report failures as rejections. See README "Storage backends".
import type { Todo } from './todo.ts';
import type { TodoId } from './value_objects.ts';

export interface TodoRepository {
  nextId(): Promise<TodoId>;
  findById(id: TodoId): Promise<Todo | undefined>;
  findAll(): Promise<Todo[]>;
  save(todo: Todo): Promise<void>;
  delete(id: TodoId): Promise<void>;
}
