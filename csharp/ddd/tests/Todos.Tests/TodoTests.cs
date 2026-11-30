using Todos.Domain;
using Todos.Domain.Events;
using Xunit;

namespace Todos.Tests;

public class TodoTests
{
    private static readonly DateTime Now = new(2026, 11, 26, 10, 0, 0, DateTimeKind.Utc);
    private static readonly DateTime Later = Now.AddMinutes(5);

    private static Todo NewTodo()
    {
        var todo = Todo.Create(new TodoId(1), new Title("Buy milk"), Description.Empty, Now);
        todo.PullEvents();
        return todo;
    }

    [Fact]
    public void Create_records_TodoCreated()
    {
        var todo = Todo.Create(new TodoId(1), new Title("Buy milk"), Description.Empty, Now);

        var created = Assert.IsType<TodoCreated>(Assert.Single(todo.PullEvents()));
        Assert.Equal(new TodoId(1), created.TodoId);
        Assert.False(todo.Completed);
        Assert.Equal(Now, todo.UpdatedAt);
    }

    [Fact]
    public void Complete_marks_done_and_records_TodoCompleted()
    {
        var todo = NewTodo();

        todo.Complete(Later);

        Assert.True(todo.Completed);
        Assert.Equal(Later, todo.UpdatedAt);
        Assert.IsType<TodoCompleted>(Assert.Single(todo.PullEvents()));
    }

    [Fact]
    public void Completing_twice_records_one_event()
    {
        var todo = NewTodo();

        todo.Complete(Later);
        todo.Complete(Later);

        Assert.Single(todo.PullEvents());
    }

    [Fact]
    public void Reopen_records_TodoReopened()
    {
        var todo = NewTodo();
        todo.Complete(Later);
        todo.PullEvents();

        todo.Reopen(Later);

        Assert.False(todo.Completed);
        Assert.IsType<TodoReopened>(Assert.Single(todo.PullEvents()));
    }

    [Fact]
    public void Rename_records_TodoRenamed_only_when_title_changes()
    {
        var todo = NewTodo();

        todo.Rename(new Title("Buy milk"), Later);
        Assert.Empty(todo.PullEvents());

        todo.Rename(new Title("Buy oat milk"), Later);
        var renamed = Assert.IsType<TodoRenamed>(Assert.Single(todo.PullEvents()));
        Assert.Equal("Buy oat milk", renamed.Title.Value);
        Assert.Equal("Buy oat milk", todo.Title.Value);
    }

    [Fact]
    public void PullEvents_clears_recorded_events()
    {
        var todo = Todo.Create(new TodoId(1), new Title("Buy milk"), Description.Empty, Now);

        todo.PullEvents();

        Assert.Empty(todo.PullEvents());
    }
}
