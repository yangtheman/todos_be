namespace Todos.Application;

public sealed record CreateTodoCommand(string Title, string? Description);

// A null field means "not present in the patch".
public sealed record UpdateTodoCommand(long Id, string? Title, string? Description, bool? Completed);
