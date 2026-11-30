using System.Globalization;
using System.Text.Json;
using StackExchange.Redis;
using Todos.Domain;

namespace Todos.Infrastructure.Persistence;

// Implements the domain's repository interface with Redis. Key layout (API.md):
//   <prefix>next_id    counter, INCR allocates an id
//   <prefix>todo:<id>  the todo as JSON, same shape as the API resource
//   <prefix>ids        sorted set, member and score = id
// ConnectionMultiplexer is thread-safe and meant to be shared, so one
// instance serves every request.
public sealed class RedisTodoRepository : ITodoRepository, IDisposable
{
    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower,
    };

    private readonly IConnectionMultiplexer _connection;
    private readonly IDatabase _db;
    private readonly string _prefix;
    private readonly RedisKey _nextIdKey;
    private readonly RedisKey _idsKey;

    public RedisTodoRepository(IConnectionMultiplexer connection, string prefix)
    {
        _connection = connection;
        _db = connection.GetDatabase();
        _prefix = prefix;
        _nextIdKey = prefix + "next_id";
        _idsKey = prefix + "ids";
    }

    // Connects or throws RedisConnectionException if the server is unreachable.
    public static RedisTodoRepository Connect(string redisUrl, string prefix) =>
        new(ConnectionMultiplexer.Connect(ParseUrl(redisUrl)), prefix);

    // redis://[[user]:password@]host[:port][/db] -> StackExchange.Redis options.
    public static ConfigurationOptions ParseUrl(string redisUrl)
    {
        if (!Uri.TryCreate(redisUrl, UriKind.Absolute, out var uri) || uri.Scheme != "redis")
        {
            throw new ArgumentException($"REDIS_URL must look like redis://host:port, got \"{redisUrl}\"");
        }

        var options = new ConfigurationOptions();
        options.EndPoints.Add(uri.Host, uri.Port > 0 ? uri.Port : 6379);

        if (uri.UserInfo.Length > 0)
        {
            var parts = uri.UserInfo.Split(':', 2);
            if (parts.Length == 2)
            {
                if (parts[0].Length > 0)
                {
                    options.User = Uri.UnescapeDataString(parts[0]);
                }
                options.Password = Uri.UnescapeDataString(parts[1]);
            }
            else
            {
                options.Password = Uri.UnescapeDataString(parts[0]);
            }
        }

        if (uri.AbsolutePath.Length > 1 &&
            int.TryParse(uri.AbsolutePath[1..], NumberStyles.None, CultureInfo.InvariantCulture, out var database))
        {
            options.DefaultDatabase = database;
        }

        return options;
    }

    public TodoId NextId() => new(_db.StringIncrement(_nextIdKey));

    public Todo? FindById(TodoId id)
    {
        var json = _db.StringGet(TodoKey(id));
        return json.IsNull ? null : ToAggregate(json.ToString());
    }

    public IReadOnlyList<Todo> FindAll()
    {
        var ids = _db.SortedSetRangeByRank(_idsKey);
        if (ids.Length == 0)
        {
            return [];
        }
        var keys = ids.Select(id => (RedisKey)$"{_prefix}todo:{id}").ToArray();
        // MGET returns values in key order, which is id order. Skip a key that
        // vanished between the two calls.
        return _db.StringGet(keys)
            .Where(json => !json.IsNull)
            .Select(json => ToAggregate(json.ToString()))
            .ToList();
    }

    // MULTI/EXEC, so the JSON and the index entry are written together.
    public void Save(Todo todo)
    {
        var transaction = _db.CreateTransaction();
        _ = transaction.StringSetAsync(TodoKey(todo.Id), JsonSerializer.Serialize(StoredTodo.From(todo), JsonOptions));
        _ = transaction.SortedSetAddAsync(_idsKey, todo.Id.Value, todo.Id.Value);
        transaction.Execute();
    }

    public void Delete(TodoId id)
    {
        var transaction = _db.CreateTransaction();
        _ = transaction.KeyDeleteAsync(TodoKey(id));
        _ = transaction.SortedSetRemoveAsync(_idsKey, id.Value);
        transaction.Execute();
    }

    public void Dispose() => _connection.Dispose();

    // TodoId.ToString formats with the invariant culture.
    private RedisKey TodoKey(TodoId id) => $"{_prefix}todo:{id}";

    private static Todo ToAggregate(string json) =>
        (JsonSerializer.Deserialize<StoredTodo>(json, JsonOptions)
            ?? throw new InvalidOperationException("stored todo is JSON null"))
        .ToAggregate();
}

// JSON stored under <prefix>todo:<id>. With the snake_case policy the keys
// match the API resource: id, title, description, completed, created_at, updated_at.
internal sealed record StoredTodo(
    long Id,
    string Title,
    string Description,
    bool Completed,
    string CreatedAt,
    string UpdatedAt)
{
    public static StoredTodo From(Todo todo) =>
        new(
            todo.Id.Value,
            todo.Title.Value,
            todo.Description.Value,
            todo.Completed,
            StoredTimestamp.Format(todo.CreatedAt),
            StoredTimestamp.Format(todo.UpdatedAt));

    // Domain.Title and Domain.Description, because this record's own
    // properties are named Title and Description.
    public Todo ToAggregate() =>
        Todo.Rehydrate(
            new TodoId(Id),
            new Domain.Title(Title),
            new Domain.Description(Description),
            Completed,
            StoredTimestamp.Parse(CreatedAt),
            StoredTimestamp.Parse(UpdatedAt));
}
