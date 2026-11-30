namespace Todos.Application;

// Use-case error: the requested todo does not exist.
public sealed class TodoNotFoundException(long id) : Exception($"todo {id} not found");
