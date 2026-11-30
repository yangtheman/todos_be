namespace Todos.Domain;

// Repository for whole Todo aggregates. The interface belongs to the domain;
// infrastructure provides the implementation.
public interface ITodoRepository
{
    TodoId NextId();

    Todo? FindById(TodoId id);

    IReadOnlyList<Todo> FindAll();

    void Save(Todo todo);

    void Delete(TodoId id);
}
