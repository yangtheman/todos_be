namespace Todos.Domain;

// Domain error: no aggregate with this id exists.
public sealed class TodoNotFoundException(TodoId id) : Exception($"todo {id} not found");
