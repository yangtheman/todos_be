namespace Todos.Application;

public sealed class DeleteTodo(ITodoRepository repository)
{
    public void Execute(long id)
    {
        if (!repository.Delete(id))
        {
            throw new TodoNotFoundException(id);
        }
    }
}
