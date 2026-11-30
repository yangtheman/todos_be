namespace Todos.Domain.Events;

// Domain events: facts the aggregate records when its behavior runs.
public abstract record DomainEvent(TodoId TodoId, DateTime OccurredAt);

public sealed record TodoCreated(TodoId TodoId, Title Title, DateTime OccurredAt) : DomainEvent(TodoId, OccurredAt);

public sealed record TodoRenamed(TodoId TodoId, Title Title, DateTime OccurredAt) : DomainEvent(TodoId, OccurredAt);

public sealed record TodoCompleted(TodoId TodoId, DateTime OccurredAt) : DomainEvent(TodoId, OccurredAt);

public sealed record TodoReopened(TodoId TodoId, DateTime OccurredAt) : DomainEvent(TodoId, OccurredAt);

public sealed record TodoDeleted(TodoId TodoId, DateTime OccurredAt) : DomainEvent(TodoId, OccurredAt);
