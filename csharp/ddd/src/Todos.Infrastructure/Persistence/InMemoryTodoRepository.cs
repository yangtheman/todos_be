using Todos.Domain;

namespace Todos.Infrastructure.Persistence;

// Implements the domain's repository interface. Registered as a singleton;
// the lock serializes access from concurrent requests.
public sealed class InMemoryTodoRepository : ITodoRepository
{
    private readonly Lock _lock = new();
    private readonly Dictionary<long, Row> _rows = new();
    private long _lastId;

    public TodoId NextId()
    {
        lock (_lock)
        {
            return new TodoId(++_lastId);
        }
    }

    public Todo? FindById(TodoId id)
    {
        lock (_lock)
        {
            return _rows.TryGetValue(id.Value, out var row) ? row.ToAggregate() : null;
        }
    }

    public IReadOnlyList<Todo> FindAll()
    {
        lock (_lock)
        {
            return _rows.Values.Select(row => row.ToAggregate()).ToList();
        }
    }

    public void Save(Todo todo)
    {
        lock (_lock)
        {
            _rows[todo.Id.Value] = Row.From(todo);
        }
    }

    public void Delete(TodoId id)
    {
        lock (_lock)
        {
            _rows.Remove(id.Value);
        }
    }

    // Stored state of one aggregate. Each load rehydrates a new aggregate,
    // so callers never share an instance with the store.
    private sealed record Row(
        long Id,
        string Title,
        string Description,
        bool Completed,
        DateTime CreatedAt,
        DateTime UpdatedAt)
    {
        public static Row From(Todo todo) =>
            new(todo.Id.Value, todo.Title.Value, todo.Description.Value, todo.Completed, todo.CreatedAt, todo.UpdatedAt);

        public Todo ToAggregate() =>
            Todo.Rehydrate(
                new TodoId(Id),
                new Domain.Title(Title),
                new Domain.Description(Description),
                Completed,
                CreatedAt,
                UpdatedAt);
    }
}
