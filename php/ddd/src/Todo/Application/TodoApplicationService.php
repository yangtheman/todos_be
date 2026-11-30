<?php

declare(strict_types=1);

namespace Todos\Todo\Application;

use Todos\Todo\Domain\Description;
use Todos\Todo\Domain\Title;
use Todos\Todo\Domain\Todo;
use Todos\Todo\Domain\TodoId;
use Todos\Todo\Domain\TodoNotFound;
use Todos\Todo\Domain\TodoRepository;

/**
 * Use-case entry point for the todo context: load the aggregate, call domain behavior,
 * save, then publish the events the aggregate recorded. Holds no business rules itself.
 */
final readonly class TodoApplicationService
{
    public function __construct(
        private TodoRepository $todos,
        private EventPublisher $events,
    ) {
    }

    /** @return list<Todo> */
    public function listTodos(): array
    {
        return $this->todos->findAll();
    }

    public function getTodo(int $id): Todo
    {
        return $this->load($id);
    }

    public function createTodo(string $title, string $description = ''): Todo
    {
        // Build value objects before nextId() so an invalid request does not consume an id.
        $validTitle = new Title($title);
        $validDescription = new Description($description);
        $todo = Todo::create($this->todos->nextId(), $validTitle, $validDescription, time());
        $this->todos->save($todo);
        $this->publish($todo);
        return $todo;
    }

    /** Translates a partial update into domain verbs. A null argument means "not requested". */
    public function updateTodo(int $id, ?string $title, ?string $description, ?bool $completed): Todo
    {
        $todo = $this->load($id);
        // Validate every field first so a bad field leaves the aggregate untouched.
        $newTitle = $title === null ? null : new Title($title);
        $newDescription = $description === null ? null : new Description($description);
        $now = time();

        if ($newTitle !== null) {
            $todo->rename($newTitle, $now);
        }
        if ($newDescription !== null) {
            $todo->changeDescription($newDescription, $now);
        }
        if ($completed === true) {
            $todo->complete($now);
        } elseif ($completed === false) {
            $todo->reopen($now);
        }

        $this->todos->save($todo);
        $this->publish($todo);
        return $todo;
    }

    public function deleteTodo(int $id): void
    {
        $todo = $this->load($id);
        $todo->delete(time());
        $this->todos->delete($todo->id);
        $this->publish($todo);
    }

    private function load(int $id): Todo
    {
        $todoId = new TodoId($id);
        return $this->todos->findById($todoId) ?? throw new TodoNotFound($todoId);
    }

    private function publish(Todo $todo): void
    {
        foreach ($todo->pullEvents() as $event) {
            $this->events->publish($event);
        }
    }
}
