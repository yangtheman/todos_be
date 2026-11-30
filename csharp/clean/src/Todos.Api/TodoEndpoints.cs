using System.Text.Json;
using Todos.Application;
using Todos.Domain;

namespace Todos.Api;

// Interface adapter: translates HTTP requests into use-case input DTOs and
// use-case results or errors into HTTP responses.
public static class TodoEndpoints
{
    public static void MapTodoEndpoints(this IEndpointRouteBuilder app)
    {
        var todos = app.MapGroup("/todos").AddEndpointFilter(MapErrors);

        todos.MapGet("/", (ListTodos listTodos) =>
            Results.Ok(listTodos.Execute().Select(TodoPresenter.Present).ToList()));

        todos.MapGet("/{id}", (string id, GetTodo getTodo) =>
            Results.Ok(TodoPresenter.Present(getTodo.Execute(RequestJson.ParseId(id)))));

        todos.MapPost("/", async (HttpRequest request, CreateTodo createTodo) =>
        {
            var body = await RequestJson.ReadObjectAsync(request);
            var input = new CreateTodoInput(
                RequestJson.RequiredString(body, "title"),
                RequestJson.OptionalString(body, "description"));
            var output = createTodo.Execute(input);
            return Results.Created($"/todos/{output.Id}", TodoPresenter.Present(output));
        });

        todos.MapPatch("/{id}", async (string id, HttpRequest request, UpdateTodo updateTodo) =>
        {
            var todoId = RequestJson.ParseId(id);
            var body = await RequestJson.ReadObjectAsync(request);
            var input = new UpdateTodoInput(
                todoId,
                RequestJson.OptionalString(body, "title"),
                RequestJson.OptionalString(body, "description"),
                RequestJson.OptionalBool(body, "completed"));
            return Results.Ok(TodoPresenter.Present(updateTodo.Execute(input)));
        });

        todos.MapDelete("/{id}", (string id, DeleteTodo deleteTodo) =>
        {
            deleteTodo.Execute(RequestJson.ParseId(id));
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
            return TodoPresenter.Error(StatusCodes.Status400BadRequest, "malformed JSON");
        }
        catch (InvalidRequestException e)
        {
            return TodoPresenter.Error(StatusCodes.Status400BadRequest, e.Message);
        }
        catch (TodoValidationException e)
        {
            return TodoPresenter.Error(StatusCodes.Status400BadRequest, e.Message);
        }
        catch (TodoNotFoundException e)
        {
            return TodoPresenter.Error(StatusCodes.Status404NotFound, e.Message);
        }
    }
}
