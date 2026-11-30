using System.Text.Json;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Routing;
using Todos.Application;
using Todos.Domain;

namespace Todos.Infrastructure.Http;

// HTTP interface for the todo context: turns requests into application-service
// calls and domain errors into status codes.
public static class TodoEndpoints
{
    public static void MapTodoEndpoints(this IEndpointRouteBuilder app)
    {
        var todos = app.MapGroup("/todos").AddEndpointFilter(MapErrors);

        todos.MapGet("/", (TodoApplicationService service) =>
            Results.Ok(service.List().Select(TodoResponse.From).ToList()));

        todos.MapGet("/{id}", (string id, TodoApplicationService service) =>
            Results.Ok(TodoResponse.From(service.Get(RequestJson.ParseId(id)))));

        todos.MapPost("/", async (HttpRequest request, TodoApplicationService service) =>
        {
            var body = await RequestJson.ReadObjectAsync(request);
            var command = new CreateTodoCommand(
                RequestJson.RequiredString(body, "title"),
                RequestJson.OptionalString(body, "description"));
            var todo = service.Create(command);
            return Results.Created($"/todos/{todo.Id}", TodoResponse.From(todo));
        });

        todos.MapPatch("/{id}", async (string id, HttpRequest request, TodoApplicationService service) =>
        {
            var todoId = RequestJson.ParseId(id);
            var body = await RequestJson.ReadObjectAsync(request);
            var command = new UpdateTodoCommand(
                todoId,
                RequestJson.OptionalString(body, "title"),
                RequestJson.OptionalString(body, "description"),
                RequestJson.OptionalBool(body, "completed"));
            return Results.Ok(TodoResponse.From(service.Update(command)));
        });

        todos.MapDelete("/{id}", (string id, TodoApplicationService service) =>
        {
            service.Delete(RequestJson.ParseId(id));
            return Results.NoContent();
        });
    }

    // Endpoint filter wrapping every handler in the group: maps known errors to status codes.
    private static async ValueTask<object?> MapErrors(EndpointFilterInvocationContext context, EndpointFilterDelegate next)
    {
        try
        {
            return await next(context);
        }
        catch (JsonException)
        {
            return Error(StatusCodes.Status400BadRequest, "malformed JSON");
        }
        catch (InvalidRequestException e)
        {
            return Error(StatusCodes.Status400BadRequest, e.Message);
        }
        catch (TodoValidationException e)
        {
            return Error(StatusCodes.Status400BadRequest, e.Message);
        }
        catch (TodoNotFoundException e)
        {
            return Error(StatusCodes.Status404NotFound, e.Message);
        }
    }

    private static IResult Error(int statusCode, string message) =>
        Results.Json(new ErrorResponse(message), statusCode: statusCode);
}
