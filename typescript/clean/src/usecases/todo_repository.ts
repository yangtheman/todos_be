// Port owned by the use-case layer. Adapters implement it; use cases depend only on this interface.
// Methods return Promises so adapters backed by network or disk I/O (Redis) can implement it
// and report failures as rejections. See README "Storage backends".
import type { Todo } from '../entities/todo.ts';

export interface TodoRepository {
  nextId(): Promise<number>;
  findAll(): Promise<Todo[]>;
  findById(id: number): Promise<Todo | undefined>;
  save(todo: Todo): Promise<void>;
  delete(id: number): Promise<boolean>;
}
