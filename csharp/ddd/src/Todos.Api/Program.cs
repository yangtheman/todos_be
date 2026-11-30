using System.Text.Json;
using Todos.Application;
using Todos.Domain;
using Todos.Infrastructure.Events;
using Todos.Infrastructure.Http;
using Todos.Infrastructure.Persistence;

// Composition root: wires the todo context's domain, application, and infrastructure together.
var builder = WebApplication.CreateBuilder(args);

var port = Environment.GetEnvironmentVariable("PORT") ?? "8602";
builder.WebHost.UseUrls($"http://127.0.0.1:{port}");

builder.Services.ConfigureHttpJsonOptions(options =>
    options.SerializerOptions.PropertyNamingPolicy = JsonNamingPolicy.SnakeCaseLower);

// STORAGE picks the repository. Built before the host starts, so a bad value
// or an unreachable database stops the process with a message instead of
// failing on the first request.
var storage = Environment.GetEnvironmentVariable("STORAGE") ?? "memory";
ITodoRepository repository;
try
{
    repository = storage switch
    {
        "memory" => new InMemoryTodoRepository(),
        "sqlite" => new SqliteTodoRepository(Environment.GetEnvironmentVariable("SQLITE_PATH") ?? "todos.db"),
        "redis" => RedisTodoRepository.Connect(
            Environment.GetEnvironmentVariable("REDIS_URL") ?? "redis://localhost:6380",
            Environment.GetEnvironmentVariable("REDIS_PREFIX") ?? "todos:csharp:ddd:"),
        _ => throw new ArgumentException($"unknown STORAGE \"{storage}\"; expected memory, sqlite, or redis"),
    };
}
catch (Exception e)
{
    Console.Error.WriteLine($"storage setup failed: {e.Message}");
    Environment.Exit(1);
    return;
}

// Factory registration, so the container disposes the repository on shutdown.
builder.Services.AddSingleton<ITodoRepository>(_ => repository);
builder.Services.AddSingleton<IDomainEventPublisher, LoggingDomainEventPublisher>();
builder.Services.AddSingleton<TodoApplicationService>();

var app = builder.Build();
app.MapTodoEndpoints();
app.Run();
