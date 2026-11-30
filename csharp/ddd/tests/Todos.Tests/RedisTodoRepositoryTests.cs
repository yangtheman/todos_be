using System.Net.Sockets;
using StackExchange.Redis;
using Todos.Domain;
using Todos.Infrastructure.Persistence;
using Xunit;

namespace Todos.Tests;

// A [Fact] that is skipped when nothing listens at REDIS_URL (default redis://localhost:6380).
public sealed class RedisFactAttribute : FactAttribute
{
    public static readonly string Url = Environment.GetEnvironmentVariable("REDIS_URL") ?? "redis://localhost:6380";

    private static readonly Lazy<bool> Reachable = new(() =>
    {
        try
        {
            var uri = new Uri(Url);
            using var client = new TcpClient();
            return client.ConnectAsync(uri.Host, uri.Port).Wait(TimeSpan.FromSeconds(1)) && client.Connected;
        }
        catch (Exception)
        {
            return false;
        }
    });

    public RedisFactAttribute()
    {
        if (!Reachable.Value)
        {
            Skip = $"Redis not reachable at {Url}";
        }
    }
}

// Each test uses its own key prefix and deletes its keys afterwards.
public sealed class RedisTodoRepositoryTests : IDisposable
{
    private static readonly DateTime Created = new(2026, 11, 26, 10, 0, 0, 123, DateTimeKind.Utc);

    private readonly string _prefix = $"todos:csharp:ddd:test:{Guid.NewGuid():N}:";
    private ConnectionMultiplexer? _connection;

    private RedisTodoRepository Open()
    {
        _connection ??= ConnectionMultiplexer.Connect(RedisTodoRepository.ParseUrl(RedisFactAttribute.Url));
        return new RedisTodoRepository(_connection, _prefix);
    }

    public void Dispose()
    {
        if (_connection is null)
        {
            return;
        }
        var server = _connection.GetServer(_connection.GetEndPoints()[0]);
        var keys = server.Keys(pattern: _prefix + "*").ToArray();
        if (keys.Length > 0)
        {
            _connection.GetDatabase().KeyDelete(keys);
        }
        _connection.Dispose();
    }

    private static Todo NewTodo(ITodoRepository repository, string title = "Buy milk", string description = "") =>
        Todo.Create(repository.NextId(), new Title(title), new Description(description), Created);

    [RedisFact]
    public void Save_then_find_rehydrates_every_field_without_events()
    {
        var repository = Open();
        var todo = NewTodo(repository, description: "2% please");
        todo.Complete(Created.AddMinutes(5));

        repository.Save(todo);
        var found = repository.FindById(todo.Id);

        Assert.NotNull(found);
        Assert.Equal(new Title("Buy milk"), found.Title);
        Assert.Equal(new Description("2% please"), found.Description);
        Assert.True(found.Completed);
        Assert.Equal(Created, found.CreatedAt);
        Assert.Equal(Created.AddMinutes(5), found.UpdatedAt);
        Assert.Empty(found.PullEvents());
    }

    [RedisFact]
    public void Stores_json_and_index_under_the_documented_keys()
    {
        var repository = Open();
        repository.Save(NewTodo(repository));

        var db = _connection!.GetDatabase();
        var json = db.StringGet(_prefix + "todo:1").ToString();
        Assert.Contains("\"title\":\"Buy milk\"", json);
        Assert.Contains("\"created_at\":", json);
        Assert.Equal((double?)1, db.SortedSetScore(_prefix + "ids", 1));
        Assert.Equal("1", db.StringGet(_prefix + "next_id").ToString());
    }

    [RedisFact]
    public void FindAll_returns_todos_in_id_order()
    {
        var repository = Open();
        var first = NewTodo(repository, title: "first");
        var second = NewTodo(repository, title: "second");
        repository.Save(second);
        repository.Save(first);

        Assert.Equal(new[] { first.Id, second.Id }, repository.FindAll().Select(todo => todo.Id));
    }

    [RedisFact]
    public void Delete_removes_json_and_index_entry()
    {
        var repository = Open();
        var todo = NewTodo(repository);
        repository.Save(todo);

        repository.Delete(todo.Id);

        Assert.Null(repository.FindById(todo.Id));
        Assert.Empty(repository.FindAll());
        Assert.Equal(0, _connection!.GetDatabase().SortedSetLength(_prefix + "ids"));
    }

    [RedisFact]
    public void Ids_are_not_reused_after_delete_and_reconnect()
    {
        var repository = Open();
        var todo = NewTodo(repository);
        repository.Save(todo);
        repository.Delete(todo.Id);

        Assert.Equal(new TodoId(2), Open().NextId());
    }
}
