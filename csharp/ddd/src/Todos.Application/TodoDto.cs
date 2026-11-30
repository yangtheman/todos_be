using Todos.Domain;

namespace Todos.Application;

// Read model handed to the HTTP layer, so callers outside the application
// layer cannot invoke aggregate behavior.
public sealed record TodoDto(
    long Id,
    string Title,
    string Description,
    bool Completed,
    DateTime CreatedAt,
    DateTime UpdatedAt)
{
    public static TodoDto From(Todo todo) =>
        new(todo.Id.Value, todo.Title.Value, todo.Description.Value, todo.Completed, todo.CreatedAt, todo.UpdatedAt);
}
