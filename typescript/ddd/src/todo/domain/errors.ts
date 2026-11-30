// Domain errors: what can go wrong in the todo domain, independent of HTTP.

export class InvalidTodo extends Error {
  override name = 'InvalidTodo';
}

export class TodoNotFound extends Error {
  override name = 'TodoNotFound';
  constructor(id: number) {
    super(`todo ${id} not found`);
  }
}
