using Todos.Domain;

namespace Todos.Application;

// Port owned by the use cases. Infrastructure implements it; use cases never see the implementation.
public interface ITodoRepository
{
    long NextId();

    Todo? FindById(long id);

    IReadOnlyList<Todo> FindAll();

    void Save(Todo todo);

    // Returns false if no todo had that id.
    bool Delete(long id);
}
