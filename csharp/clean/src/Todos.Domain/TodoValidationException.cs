namespace Todos.Domain;

// Domain error: a value breaks an entity rule.
public sealed class TodoValidationException(string message) : Exception(message);
