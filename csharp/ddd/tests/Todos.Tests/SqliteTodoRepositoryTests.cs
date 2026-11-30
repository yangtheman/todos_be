using Microsoft.Data.Sqlite;
using Todos.Application;
using Todos.Domain;
using Todos.Domain.Events;
using Todos.Infrastructure.Persistence;
using Xunit;

namespace Todos.Tests;

// Runs against a temporary SQLite file, deleted after each test.
public sealed class SqliteTodoRepositoryTests : IDisposable
{
    private static readonly DateTime Created = new(2026, 11, 26, 10, 0, 0, 123, DateTimeKind.Utc);

    private readonly string _path = Path.Combine(Path.GetTempPath(), $"todos-ddd-test-{Guid.NewGuid():N}.db");

    public void Dispose()
    {
        // Pooled connections keep the file open; release them before deleting.
        SqliteConnection.ClearAllPools();
        foreach (var suffix in new[] { "", "-wal", "-shm", "-journal" })
        {
            File.Delete(_path + suffix);
        }
    }

    private static Todo NewTodo(ITodoRepository repository, string title = "Buy milk", string description = "") =>
        Todo.Create(repository.NextId(), new Title(title), new Description(description), Created);

    [Fact]
    public void Save_then_find_rehydrates_every_field_without_events()
    {
        var repository = new SqliteTodoRepository(_path);
        var todo = NewTodo(repository, description: "2% please");
        todo.Complete(Created.AddMinutes(5));

        repository.Save(todo);
        var found = repository.FindById(todo.Id);

        Assert.NotNull(found);
        Assert.Equal(todo.Id, found.Id);
        Assert.Equal(new Title("Buy milk"), found.Title);
        Assert.Equal(new Description("2% please"), found.Description);
        Assert.True(found.Completed);
        Assert.Equal(Created, found.CreatedAt);
        Assert.Equal(Created.AddMinutes(5), found.UpdatedAt);
        Assert.Equal(DateTimeKind.Utc, found.CreatedAt.Kind);
        Assert.Empty(found.PullEvents());
    }

    [Fact]
    public void Save_overwrites_an_existing_row()
    {
        var repository = new SqliteTodoRepository(_path);
        var todo = NewTodo(repository, title: "old");
        repository.Save(todo);

        todo.Rename(new Title("new"), Created.AddMinutes(1));
        repository.Save(todo);

        Assert.Equal(new Title("new"), repository.FindById(todo.Id)?.Title);
        Assert.Single(repository.FindAll());
    }

    [Fact]
    public void FindAll_returns_todos_in_id_order()
    {
        var repository = new SqliteTodoRepository(_path);
        var first = NewTodo(repository, title: "first");
        var second = NewTodo(repository, title: "second");
        repository.Save(second);
        repository.Save(first);

        Assert.Equal(new[] { first.Id, second.Id }, repository.FindAll().Select(todo => todo.Id));
    }

    [Fact]
    public void Delete_removes_the_row()
    {
        var repository = new SqliteTodoRepository(_path);
        var todo = NewTodo(repository);
        repository.Save(todo);

        repository.Delete(todo.Id);

        Assert.Null(repository.FindById(todo.Id));
        Assert.Empty(repository.FindAll());
    }

    [Fact]
    public void Ids_are_not_reused_after_delete_and_reopen()
    {
        var repository = new SqliteTodoRepository(_path);
        Assert.Equal(new TodoId(1), repository.NextId());
        var second = NewTodo(repository);
        repository.Save(second);
        repository.Delete(second.Id);

        var reopened = new SqliteTodoRepository(_path);

        Assert.Equal(new TodoId(3), reopened.NextId());
    }

    [Fact]
    public void Application_service_works_against_sqlite()
    {
        var service = new TodoApplicationService(new SqliteTodoRepository(_path), new NoOpPublisher());
        var created = service.Create(new CreateTodoCommand("  Buy milk ", null));

        service.Update(new UpdateTodoCommand(created.Id, null, null, true));

        var fetched = service.Get(created.Id);
        Assert.Equal("Buy milk", fetched.Title);
        Assert.Equal("", fetched.Description);
        Assert.True(fetched.Completed);
    }

    private sealed class NoOpPublisher : IDomainEventPublisher
    {
        public void Publish(IReadOnlyList<DomainEvent> events)
        {
        }
    }
}
