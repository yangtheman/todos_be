using Todos.Domain;

namespace Todos.Application;

// Application service: loads aggregates, calls domain behavior, saves, then publishes events.
// Holds no business rules; those live in the aggregate and value objects.
public sealed class TodoApplicationService(ITodoRepository repository, IDomainEventPublisher publisher)
{
    public IReadOnlyList<TodoDto> List() =>
        repository.FindAll()
            .OrderBy(todo => todo.Id.Value)
            .Select(TodoDto.From)
            .ToList();

    public TodoDto Get(long id) => TodoDto.From(Load(new TodoId(id)));

    public TodoDto Create(CreateTodoCommand command)
    {
        // Build value objects first so invalid input fails before an id is taken.
        var title = new Title(command.Title);
        var description = command.Description is null ? Description.Empty : new Description(command.Description);

        var todo = Todo.Create(repository.NextId(), title, description, DateTime.UtcNow);
        SaveAndPublish(todo);
        return TodoDto.From(todo);
    }

    // Translates a patch into domain verbs: rename, changeDescription, complete, reopen.
    public TodoDto Update(UpdateTodoCommand command)
    {
        var todo = Load(new TodoId(command.Id));

        // Validate every field before changing the aggregate.
        var title = command.Title is null ? null : new Title(command.Title);
        var description = command.Description is null ? null : new Description(command.Description);
        var now = DateTime.UtcNow;

        if (title is not null)
        {
            todo.Rename(title, now);
        }
        if (description is not null)
        {
            todo.ChangeDescription(description, now);
        }
        if (command.Completed == true)
        {
            todo.Complete(now);
        }
        else if (command.Completed == false)
        {
            todo.Reopen(now);
        }

        SaveAndPublish(todo);
        return TodoDto.From(todo);
    }

    public void Delete(long id)
    {
        var todo = Load(new TodoId(id));
        todo.Delete(DateTime.UtcNow);
        repository.Delete(todo.Id);
        publisher.Publish(todo.PullEvents());
    }

    private Todo Load(TodoId id) => repository.FindById(id) ?? throw new TodoNotFoundException(id);

    private void SaveAndPublish(Todo todo)
    {
        repository.Save(todo);
        publisher.Publish(todo.PullEvents());
    }
}
