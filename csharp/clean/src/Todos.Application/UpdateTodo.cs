namespace Todos.Application;

// Applies a partial patch: only fields present in the input change.
public sealed class UpdateTodo(ITodoRepository repository)
{
    public TodoOutput Execute(UpdateTodoInput input)
    {
        var todo = repository.FindById(input.Id) ?? throw new TodoNotFoundException(input.Id);

        if (input.Title is not null)
        {
            todo.Title = input.Title;
        }
        if (input.Description is not null)
        {
            todo.Description = input.Description;
        }
        if (input.Completed is bool completed)
        {
            todo.Completed = completed;
        }
        todo.UpdatedAt = DateTime.UtcNow;

        repository.Save(todo);
        return TodoOutput.From(todo);
    }
}
