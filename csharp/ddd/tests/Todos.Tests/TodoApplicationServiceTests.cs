using Todos.Application;
using Todos.Domain;
using Todos.Domain.Events;
using Todos.Infrastructure.Persistence;
using Xunit;

namespace Todos.Tests;

public class TodoApplicationServiceTests
{
    private readonly RecordingPublisher _publisher = new();
    private readonly TodoApplicationService _service;

    public TodoApplicationServiceTests()
    {
        _service = new TodoApplicationService(new InMemoryTodoRepository(), _publisher);
    }

    [Fact]
    public void Create_saves_todo_and_publishes_TodoCreated()
    {
        var todo = _service.Create(new CreateTodoCommand("  Buy milk  ", null));

        Assert.Equal(1, todo.Id);
        Assert.Equal("Buy milk", todo.Title);
        Assert.Equal("", todo.Description);
        Assert.IsType<TodoCreated>(Assert.Single(_publisher.Published));
        Assert.Equal("Buy milk", _service.Get(1).Title);
    }

    [Fact]
    public void Patch_completed_true_becomes_Complete()
    {
        var created = _service.Create(new CreateTodoCommand("Buy milk", "2% please"));
        _publisher.Published.Clear();

        var updated = _service.Update(new UpdateTodoCommand(created.Id, null, null, true));

        Assert.True(updated.Completed);
        Assert.Equal("Buy milk", updated.Title);
        Assert.Equal("2% please", updated.Description);
        Assert.IsType<TodoCompleted>(Assert.Single(_publisher.Published));
    }

    [Fact]
    public void Invalid_patch_changes_nothing_and_publishes_nothing()
    {
        var created = _service.Create(new CreateTodoCommand("Buy milk", null));
        _publisher.Published.Clear();

        Assert.Throws<TodoValidationException>(() =>
            _service.Update(new UpdateTodoCommand(created.Id, "New title", new string('d', 2001), null)));

        Assert.Equal("Buy milk", _service.Get(created.Id).Title);
        Assert.Empty(_publisher.Published);
    }

    [Fact]
    public void Missing_todo_throws_not_found()
    {
        Assert.Throws<TodoNotFoundException>(() => _service.Update(new UpdateTodoCommand(999, null, null, true)));
    }

    [Fact]
    public void Delete_removes_todo_and_publishes_TodoDeleted()
    {
        var created = _service.Create(new CreateTodoCommand("Buy milk", null));
        _publisher.Published.Clear();

        _service.Delete(created.Id);

        Assert.IsType<TodoDeleted>(Assert.Single(_publisher.Published));
        Assert.Throws<TodoNotFoundException>(() => _service.Get(created.Id));
    }

    [Fact]
    public void Rejected_create_does_not_consume_an_id()
    {
        _service.Create(new CreateTodoCommand("First", null));
        Assert.Throws<TodoValidationException>(() => _service.Create(new CreateTodoCommand("   ", null)));

        Assert.Equal(2, _service.Create(new CreateTodoCommand("Second", null)).Id);
    }

    private sealed class RecordingPublisher : IDomainEventPublisher
    {
        public List<DomainEvent> Published { get; } = new();

        public void Publish(IReadOnlyList<DomainEvent> events) => Published.AddRange(events);
    }
}
