using Todos.Domain.Events;

namespace Todos.Domain;

// Aggregate root. State changes only through the behavior methods below,
// each of which records a domain event when something actually changes.
public sealed class Todo
{
    private readonly List<DomainEvent> _events = new();

    private Todo(TodoId id, Title title, Description description, bool completed, DateTime createdAt, DateTime updatedAt)
    {
        Id = id;
        Title = title;
        Description = description;
        Completed = completed;
        CreatedAt = createdAt;
        UpdatedAt = updatedAt;
    }

    public TodoId Id { get; }

    public Title Title { get; private set; }

    public Description Description { get; private set; }

    public bool Completed { get; private set; }

    public DateTime CreatedAt { get; }

    public DateTime UpdatedAt { get; private set; }

    public static Todo Create(TodoId id, Title title, Description description, DateTime now)
    {
        var todo = new Todo(id, title, description, completed: false, createdAt: now, updatedAt: now);
        todo._events.Add(new TodoCreated(id, title, now));
        return todo;
    }

    // Rebuilds an aggregate from stored state. Records no events.
    public static Todo Rehydrate(TodoId id, Title title, Description description, bool completed, DateTime createdAt, DateTime updatedAt) =>
        new(id, title, description, completed, createdAt, updatedAt);

    public void Rename(Title title, DateTime now)
    {
        if (title == Title)
        {
            return;
        }
        Title = title;
        UpdatedAt = now;
        _events.Add(new TodoRenamed(Id, title, now));
    }

    // No event: ARCHITECTURE.md defines none for description changes.
    public void ChangeDescription(Description description, DateTime now)
    {
        if (description == Description)
        {
            return;
        }
        Description = description;
        UpdatedAt = now;
    }

    public void Complete(DateTime now)
    {
        if (Completed)
        {
            return;
        }
        Completed = true;
        UpdatedAt = now;
        _events.Add(new TodoCompleted(Id, now));
    }

    public void Reopen(DateTime now)
    {
        if (!Completed)
        {
            return;
        }
        Completed = false;
        UpdatedAt = now;
        _events.Add(new TodoReopened(Id, now));
    }

    // Records the deletion. The repository removes the aggregate.
    public void Delete(DateTime now) => _events.Add(new TodoDeleted(Id, now));

    // Returns recorded events and clears them, so each event is published once.
    public IReadOnlyList<DomainEvent> PullEvents()
    {
        var events = _events.ToArray();
        _events.Clear();
        return events;
    }
}
