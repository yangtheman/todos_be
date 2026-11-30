using Todos.Domain;

namespace Todos.Application;

public sealed class CreateTodo(ITodoRepository repository)
{
    public TodoOutput Execute(CreateTodoInput input)
    {
        // Validate before taking an id so rejected requests do not consume one.
        var title = Todo.NormalizeTitle(input.Title);
        var description = Todo.CheckDescription(input.Description ?? "");

        var todo = new Todo(repository.NextId(), title, description, DateTime.UtcNow);
        repository.Save(todo);
        return TodoOutput.From(todo);
    }
}
