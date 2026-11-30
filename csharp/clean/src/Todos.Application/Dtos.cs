using Todos.Domain;

namespace Todos.Application;

// Input and output DTOs. Plain data, so callers never hold a live entity.

public sealed record CreateTodoInput(string Title, string? Description);

// A null field means "not present in the patch".
public sealed record UpdateTodoInput(long Id, string? Title, string? Description, bool? Completed);

public sealed record TodoOutput(
    long Id,
    string Title,
    string Description,
    bool Completed,
    DateTime CreatedAt,
    DateTime UpdatedAt)
{
    public static TodoOutput From(Todo todo) =>
        new(todo.Id, todo.Title, todo.Description, todo.Completed, todo.CreatedAt, todo.UpdatedAt);
}
