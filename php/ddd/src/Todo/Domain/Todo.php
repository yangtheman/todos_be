<?php

declare(strict_types=1);

namespace Todos\Todo\Domain;

/**
 * Aggregate root. State changes only through the behavior methods below; properties are
 * publicly readable but privately writable (PHP 8.4 asymmetric visibility), so there are no setters.
 * Each behavior records a domain event; the application service publishes them after saving.
 */
final class Todo
{
    /** @var list<DomainEvent> */
    private array $events = [];

    private function __construct(
        public readonly TodoId $id,
        public private(set) Title $title,
        public private(set) Description $description,
        public private(set) bool $completed,
        public readonly int $createdAt,
        public private(set) int $updatedAt,
    ) {
    }

    public static function create(TodoId $id, Title $title, Description $description, int $now): self
    {
        $todo = new self($id, $title, $description, false, $now, $now);
        $todo->record(new TodoCreated($id->value, $title->value, $now));
        return $todo;
    }

    /** Rebuilds a stored aggregate without recording events. Used by repositories. */
    public static function reconstitute(
        TodoId $id,
        Title $title,
        Description $description,
        bool $completed,
        int $createdAt,
        int $updatedAt,
    ): self {
        return new self($id, $title, $description, $completed, $createdAt, $updatedAt);
    }

    public function rename(Title $title, int $now): void
    {
        if ($title->equals($this->title)) {
            return;
        }
        $this->title = $title;
        $this->updatedAt = $now;
        $this->record(new TodoRenamed($this->id->value, $title->value, $now));
    }

    public function changeDescription(Description $description, int $now): void
    {
        if ($description->equals($this->description)) {
            return;
        }
        $this->description = $description;
        $this->updatedAt = $now;
    }

    public function complete(int $now): void
    {
        if ($this->completed) {
            return;
        }
        $this->completed = true;
        $this->updatedAt = $now;
        $this->record(new TodoCompleted($this->id->value, $now));
    }

    public function reopen(int $now): void
    {
        if (!$this->completed) {
            return;
        }
        $this->completed = false;
        $this->updatedAt = $now;
        $this->record(new TodoReopened($this->id->value, $now));
    }

    public function delete(int $now): void
    {
        $this->record(new TodoDeleted($this->id->value, $now));
    }

    /**
     * Returns recorded events and clears them, so each event is published once.
     *
     * @return list<DomainEvent>
     */
    public function pullEvents(): array
    {
        $events = $this->events;
        $this->events = [];
        return $events;
    }

    private function record(DomainEvent $event): void
    {
        $this->events[] = $event;
    }
}
