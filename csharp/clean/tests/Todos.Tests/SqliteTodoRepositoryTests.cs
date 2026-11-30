using Microsoft.Data.Sqlite;
using Todos.Application;
using Todos.Domain;
using Todos.Infrastructure;
using Xunit;

namespace Todos.Tests;

// Runs against a temporary SQLite file, deleted after each test.
public sealed class SqliteTodoRepositoryTests : IDisposable
{
    private static readonly DateTime Created = new(2026, 11, 26, 10, 0, 0, 123, DateTimeKind.Utc);

    private readonly string _path = Path.Combine(Path.GetTempPath(), $"todos-clean-test-{Guid.NewGuid():N}.db");

    public void Dispose()
    {
        // Pooled connections keep the file open; release them before deleting.
        SqliteConnection.ClearAllPools();
        foreach (var suffix in new[] { "", "-wal", "-shm", "-journal" })
        {
            File.Delete(_path + suffix);
        }
    }

    [Fact]
    public void Save_then_find_round_trips_every_field()
    {
        var repository = new SqliteTodoRepository(_path);
        var todo = new Todo(repository.NextId(), "Buy milk", "2% please", Created)
        {
            Completed = true,
            UpdatedAt = Created.AddMinutes(5),
        };

        repository.Save(todo);
        var found = repository.FindById(todo.Id);

        Assert.NotNull(found);
        Assert.Equal(todo.Id, found.Id);
        Assert.Equal("Buy milk", found.Title);
        Assert.Equal("2% please", found.Description);
        Assert.True(found.Completed);
        Assert.Equal(Created, found.CreatedAt);
        Assert.Equal(Created.AddMinutes(5), found.UpdatedAt);
        Assert.Equal(DateTimeKind.Utc, found.CreatedAt.Kind);
    }

    [Fact]
    public void Save_overwrites_an_existing_row()
    {
        var repository = new SqliteTodoRepository(_path);
        var todo = new Todo(repository.NextId(), "old", "", Created);
        repository.Save(todo);

        todo.Title = "new";
        repository.Save(todo);

        Assert.Equal("new", repository.FindById(todo.Id)?.Title);
        Assert.Single(repository.FindAll());
    }

    [Fact]
    public void FindAll_returns_todos_in_id_order()
    {
        var repository = new SqliteTodoRepository(_path);
        var first = new Todo(repository.NextId(), "first", "", Created);
        var second = new Todo(repository.NextId(), "second", "", Created);
        repository.Save(second);
        repository.Save(first);

        Assert.Equal(new[] { first.Id, second.Id }, repository.FindAll().Select(todo => todo.Id));
    }

    [Fact]
    public void Delete_reports_whether_a_row_existed()
    {
        var repository = new SqliteTodoRepository(_path);
        var todo = new Todo(repository.NextId(), "t", "", Created);
        repository.Save(todo);

        Assert.True(repository.Delete(todo.Id));
        Assert.False(repository.Delete(todo.Id));
        Assert.Null(repository.FindById(todo.Id));
    }

    [Fact]
    public void Ids_are_not_reused_after_delete_and_reopen()
    {
        var repository = new SqliteTodoRepository(_path);
        Assert.Equal(1, repository.NextId());
        var second = new Todo(repository.NextId(), "t", "", Created);
        repository.Save(second);
        repository.Delete(second.Id);

        var reopened = new SqliteTodoRepository(_path);

        Assert.Equal(3, reopened.NextId());
    }

    [Fact]
    public void Use_cases_work_against_sqlite()
    {
        var repository = new SqliteTodoRepository(_path);
        var created = new CreateTodo(repository).Execute(new CreateTodoInput("  Buy milk ", null));

        new UpdateTodo(repository).Execute(new UpdateTodoInput(created.Id, null, null, true));

        var fetched = new GetTodo(repository).Execute(created.Id);
        Assert.Equal("Buy milk", fetched.Title);
        Assert.Equal("", fetched.Description);
        Assert.True(fetched.Completed);
    }
}
