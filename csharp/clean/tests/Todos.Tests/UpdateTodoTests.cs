using Todos.Application;
using Todos.Domain;
using Todos.Infrastructure;
using Xunit;

namespace Todos.Tests;

public class UpdateTodoTests
{
    private readonly InMemoryTodoRepository _repository = new();

    private TodoOutput Seed(string title = "Buy milk", string description = "2% please") =>
        new CreateTodo(_repository).Execute(new CreateTodoInput(title, description));

    [Fact]
    public void Completing_changes_only_completed()
    {
        var created = Seed();

        var updated = new UpdateTodo(_repository).Execute(new UpdateTodoInput(created.Id, null, null, true));

        Assert.True(updated.Completed);
        Assert.Equal("Buy milk", updated.Title);
        Assert.Equal("2% please", updated.Description);
        Assert.True(new GetTodo(_repository).Execute(created.Id).Completed);
    }

    [Fact]
    public void Renaming_trims_and_keeps_completed()
    {
        var created = Seed();
        var updateTodo = new UpdateTodo(_repository);
        updateTodo.Execute(new UpdateTodoInput(created.Id, null, null, true));

        var updated = updateTodo.Execute(new UpdateTodoInput(created.Id, "  Buy oat milk ", null, null));

        Assert.Equal("Buy oat milk", updated.Title);
        Assert.True(updated.Completed);
    }

    [Fact]
    public void Invalid_patch_leaves_stored_todo_unchanged()
    {
        var created = Seed();

        Assert.Throws<TodoValidationException>(() =>
            new UpdateTodo(_repository).Execute(new UpdateTodoInput(created.Id, "New title", new string('d', 2001), null)));

        Assert.Equal("Buy milk", new GetTodo(_repository).Execute(created.Id).Title);
    }

    [Fact]
    public void Missing_todo_throws_not_found()
    {
        Assert.Throws<TodoNotFoundException>(() =>
            new UpdateTodo(_repository).Execute(new UpdateTodoInput(999, null, null, true)));
    }

    [Fact]
    public void Rejected_create_does_not_consume_an_id()
    {
        Seed();
        Assert.Throws<TodoValidationException>(() => Seed(title: "   "));

        Assert.Equal(2, Seed().Id);
    }
}
