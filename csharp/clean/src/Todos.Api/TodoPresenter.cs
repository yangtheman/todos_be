using System.Globalization;
using Todos.Application;

namespace Todos.Api;

// JSON shapes. Property names become snake_case through the serializer's naming policy.
public sealed record TodoResponse(
    long Id,
    string Title,
    string Description,
    bool Completed,
    string CreatedAt,
    string UpdatedAt);

public sealed record ErrorResponse(string Error);

// Presenter: converts use-case output into the HTTP response shape.
public static class TodoPresenter
{
    private const string Rfc3339Utc = "yyyy-MM-dd'T'HH:mm:ss'Z'";

    public static TodoResponse Present(TodoOutput todo) =>
        new(
            todo.Id,
            todo.Title,
            todo.Description,
            todo.Completed,
            todo.CreatedAt.ToString(Rfc3339Utc, CultureInfo.InvariantCulture),
            todo.UpdatedAt.ToString(Rfc3339Utc, CultureInfo.InvariantCulture));

    public static IResult Error(int statusCode, string message) =>
        Results.Json(new ErrorResponse(message), statusCode: statusCode);
}
