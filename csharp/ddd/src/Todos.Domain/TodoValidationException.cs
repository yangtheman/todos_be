namespace Todos.Domain;

// Domain error: a value object or the aggregate rejected a value.
public sealed class TodoValidationException(string message) : Exception(message);
