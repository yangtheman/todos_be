namespace Todos.Application;

public sealed class ListTodos(ITodoRepository repository)
{
    public IReadOnlyList<TodoOutput> Execute() =>
        repository.FindAll()
            .OrderBy(todo => todo.Id)
            .Select(TodoOutput.From)
            .ToList();
}
