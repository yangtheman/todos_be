using System.Net.Sockets;
using StackExchange.Redis;
using Todos.Domain;
using Todos.Infrastructure;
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

    private readonly string _prefix = $"todos:csharp:clean:test:{Guid.NewGuid():N}:";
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

    [RedisFact]
    public void Save_then_find_round_trips_every_field()
    {
        var repository = Open();
        var todo = new Todo(repository.NextId(), "Buy milk", "2% please", Created)
        {
            Completed = true,
            UpdatedAt = Created.AddMinutes(5),
        };

        repository.Save(todo);
        var found = repository.FindById(todo.Id);

        Assert.NotNull(found);
        Assert.Equal("Buy milk", found.Title);
        Assert.Equal("2% please", found.Description);
        Assert.True(found.Completed);
        Assert.Equal(Created, found.CreatedAt);
        Assert.Equal(Created.AddMinutes(5), found.UpdatedAt);
    }

    [RedisFact]
    public void Stores_json_and_index_under_the_documented_keys()
    {
        var repository = Open();
        var todo = new Todo(repository.NextId(), "Buy milk", "", Created);
        repository.Save(todo);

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
        var first = new Todo(repository.NextId(), "first", "", Created);
        var second = new Todo(repository.NextId(), "second", "", Created);
        repository.Save(second);
        repository.Save(first);

        Assert.Equal(new[] { first.Id, second.Id }, repository.FindAll().Select(todo => todo.Id));
    }

    [RedisFact]
    public void Delete_removes_json_and_index_entry()
    {
        var repository = Open();
        var todo = new Todo(repository.NextId(), "t", "", Created);
        repository.Save(todo);

        Assert.True(repository.Delete(todo.Id));
        Assert.False(repository.Delete(todo.Id));
        Assert.Null(repository.FindById(todo.Id));
        Assert.Empty(repository.FindAll());
    }

    [RedisFact]
    public void Ids_are_not_reused_after_delete_and_reconnect()
    {
        var repository = Open();
        var todo = new Todo(repository.NextId(), "t", "", Created);
        repository.Save(todo);
        repository.Delete(todo.Id);

        Assert.Equal(2, Open().NextId());
    }
}
