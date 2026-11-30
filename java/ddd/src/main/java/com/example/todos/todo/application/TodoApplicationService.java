package com.example.todos.todo.application;

import com.example.todos.todo.domain.Description;
import com.example.todos.todo.domain.Title;
import com.example.todos.todo.domain.Todo;
import com.example.todos.todo.domain.TodoId;
import com.example.todos.todo.domain.TodoNotFoundException;
import com.example.todos.todo.domain.TodoRepository;

import java.time.Clock;
import java.time.Instant;
import java.util.List;

/**
 * Runs each operation on the Todo aggregate: load it, call domain behavior, save it,
 * then publish the events it recorded. Holds no business rules itself.
 */
public class TodoApplicationService {

    private final TodoRepository repository;
    private final DomainEventPublisher publisher;
    private final Clock clock;

    public TodoApplicationService(TodoRepository repository, DomainEventPublisher publisher, Clock clock) {
        this.repository = repository;
        this.publisher = publisher;
        this.clock = clock;
    }

    public List<Todo> listTodos() {
        return repository.findAll();
    }

    public Todo getTodo(long id) {
        return load(new TodoId(id));
    }

    public Todo createTodo(CreateTodoCommand command) {
        // Build value objects first so invalid input never reserves an id.
        Title title = new Title(command.title());
        Description description = command.description() == null
                ? Description.EMPTY
                : new Description(command.description());

        Todo todo = Todo.create(repository.nextId(), title, description, clock.instant());
        return saveAndPublish(todo);
    }

    /** Translates a partial update into domain verbs: rename, changeDescription, complete, reopen. */
    public Todo updateTodo(UpdateTodoCommand command) {
        TodoId id = new TodoId(command.id());
        Title title = command.title() == null ? null : new Title(command.title());
        Description description = command.description() == null ? null : new Description(command.description());

        Todo todo = load(id);
        Instant now = clock.instant();
        if (title != null) {
            todo.rename(title, now);
        }
        if (description != null) {
            todo.changeDescription(description, now);
        }
        if (command.completed() != null) {
            if (command.completed()) {
                todo.complete(now);
            } else {
                todo.reopen(now);
            }
        }
        return saveAndPublish(todo);
    }

    public void deleteTodo(long id) {
        Todo todo = load(new TodoId(id));
        todo.delete(clock.instant());
        repository.delete(todo.id());
        publisher.publish(todo.pullEvents());
    }

    private Todo load(TodoId id) {
        return repository.findById(id).orElseThrow(() -> new TodoNotFoundException(id));
    }

    private Todo saveAndPublish(Todo todo) {
        repository.save(todo);
        publisher.publish(todo.pullEvents());
        return todo;
    }
}
