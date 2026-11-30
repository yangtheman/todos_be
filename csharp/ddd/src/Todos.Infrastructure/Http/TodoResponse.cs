using System.Globalization;
using Todos.Application;

namespace Todos.Infrastructure.Http;

// JSON shapes. Property names become snake_case through the serializer's naming policy.
public sealed record TodoResponse(
    long Id,
    string Title,
    string Description,
    bool Completed,
    string CreatedAt,
    string UpdatedAt)
{
    private const string Rfc3339Utc = "yyyy-MM-dd'T'HH:mm:ss'Z'";

    public static TodoResponse From(TodoDto todo) =>
        new(
            todo.Id,
            todo.Title,
            todo.Description,
            todo.Completed,
            todo.CreatedAt.ToString(Rfc3339Utc, CultureInfo.InvariantCulture),
            todo.UpdatedAt.ToString(Rfc3339Utc, CultureInfo.InvariantCulture));
}

public sealed record ErrorResponse(string Error);
