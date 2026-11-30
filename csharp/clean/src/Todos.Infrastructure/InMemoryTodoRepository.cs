using Todos.Application;
using Todos.Domain;

namespace Todos.Infrastructure;

// Adapter implementing the ITodoRepository port. Registered as a singleton;
// the lock serializes access from concurrent requests.
public sealed class InMemoryTodoRepository : ITodoRepository
{
    private readonly Lock _lock = new();
    private readonly Dictionary<long, Row> _rows = new();
    private long _lastId;

    public long NextId()
    {
        lock (_lock)
        {
            return ++_lastId;
        }
    }

    public Todo? FindById(long id)
    {
        lock (_lock)
        {
            return _rows.TryGetValue(id, out var row) ? row.ToEntity() : null;
        }
    }

    public IReadOnlyList<Todo> FindAll()
    {
        lock (_lock)
        {
            return _rows.Values.Select(row => row.ToEntity()).ToList();
        }
    }

    public void Save(Todo todo)
    {
        lock (_lock)
        {
            _rows[todo.Id] = Row.From(todo);
        }
    }

    public bool Delete(long id)
    {
        lock (_lock)
        {
            return _rows.Remove(id);
        }
    }

    // Stored copy of a todo. Callers get fresh entities, so a change is only
    // visible to others after Save, as with a real database.
    private sealed record Row(
        long Id,
        string Title,
        string Description,
        bool Completed,
        DateTime CreatedAt,
        DateTime UpdatedAt)
    {
        public static Row From(Todo todo) =>
            new(todo.Id, todo.Title, todo.Description, todo.Completed, todo.CreatedAt, todo.UpdatedAt);

        public Todo ToEntity() =>
            new(Id, Title, Description, CreatedAt) { Completed = Completed, UpdatedAt = UpdatedAt };
    }
}
