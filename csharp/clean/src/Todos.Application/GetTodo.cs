namespace Todos.Application;

public sealed class GetTodo(ITodoRepository repository)
{
    public TodoOutput Execute(long id)
    {
        var todo = repository.FindById(id) ?? throw new TodoNotFoundException(id);
        return TodoOutput.From(todo);
    }
}
