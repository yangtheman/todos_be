// Application service: one method per use of the API. Loads the aggregate, calls
// domain behavior, saves, then publishes the events the aggregate recorded.
import { TodoNotFound } from '../domain/errors.ts';
import { Todo } from '../domain/todo.ts';
import type { TodoRepository } from '../domain/todo_repository.ts';
import { Description, Title, TodoId } from '../domain/value_objects.ts';
import type { EventPublisher } from './event_publisher.ts';

export type TodoView = {
  id: number;
  title: string;
  description: string;
  completed: boolean;
  createdAt: Date;
  updatedAt: Date;
};

export type TodoChanges = { title?: string; description?: string; completed?: boolean };

export class TodoApplicationService {
  #todos: TodoRepository;
  #events: EventPublisher;

  constructor(todos: TodoRepository, events: EventPublisher) {
    this.#todos = todos;
    this.#events = events;
  }

  async listTodos(): Promise<TodoView[]> {
    return (await this.#todos.findAll()).map(toView);
  }

  async getTodo(id: number): Promise<TodoView> {
    return toView(await this.#load(id));
  }

  async createTodo(title: string, description = ''): Promise<TodoView> {
    // Build value objects first: invalid input throws before an id is taken.
    const validTitle = new Title(title);
    const validDescription = new Description(description);
    const todo = Todo.create(await this.#todos.nextId(), validTitle, validDescription);
    await this.#saveAndPublish(todo);
    return toView(todo);
  }

  // Translates a partial patch into domain verbs. All value objects are built
  // before any method runs, so invalid input leaves the aggregate untouched.
  async updateTodo(id: number, changes: TodoChanges): Promise<TodoView> {
    const todo = await this.#load(id);
    const title = changes.title === undefined ? undefined : new Title(changes.title);
    const description =
      changes.description === undefined ? undefined : new Description(changes.description);

    if (title) todo.rename(title);
    if (description) todo.changeDescription(description);
    if (changes.completed === true) todo.complete();
    if (changes.completed === false) todo.reopen();

    await this.#saveAndPublish(todo);
    return toView(todo);
  }

  async deleteTodo(id: number): Promise<void> {
    const todo = await this.#load(id);
    todo.delete();
    await this.#todos.delete(todo.id);
    this.#events.publish(todo.pullEvents());
  }

  async #load(id: number): Promise<Todo> {
    const todo = await this.#todos.findById(new TodoId(id));
    if (!todo) throw new TodoNotFound(id);
    return todo;
  }

  async #saveAndPublish(todo: Todo): Promise<void> {
    await this.#todos.save(todo);
    this.#events.publish(todo.pullEvents());
  }
}

function toView(todo: Todo): TodoView {
  return {
    id: todo.id.value,
    title: todo.title.value,
    description: todo.description.value,
    completed: todo.completed,
    createdAt: todo.createdAt,
    updatedAt: todo.updatedAt,
  };
}
