<?php

declare(strict_types=1);

namespace Todos\Todo\Domain;

/** Loads and stores whole Todo aggregates. Lives in the domain; infrastructure implements it. */
interface TodoRepository
{
    public function nextId(): TodoId;

    public function findById(TodoId $id): ?Todo;

    /** @return list<Todo> sorted by id */
    public function findAll(): array;

    public function save(Todo $todo): void;

    public function delete(TodoId $id): void;
}
