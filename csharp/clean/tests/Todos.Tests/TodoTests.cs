using Todos.Domain;
using Xunit;

namespace Todos.Tests;

public class TodoTests
{
    private static readonly DateTime Now = new(2026, 11, 26, 10, 0, 0, DateTimeKind.Utc);

    [Fact]
    public void New_todo_trims_title_and_starts_open()
    {
        var todo = new Todo(1, "  Buy milk  ", "", Now);

        Assert.Equal("Buy milk", todo.Title);
        Assert.False(todo.Completed);
        Assert.Equal(Now, todo.CreatedAt);
        Assert.Equal(Now, todo.UpdatedAt);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public void Blank_title_is_rejected(string title)
    {
        Assert.Throws<TodoValidationException>(() => new Todo(1, title, "", Now));
    }

    [Fact]
    public void Title_length_limit_is_200()
    {
        var todo = new Todo(1, new string('a', 200), "", Now);

        Assert.Equal(200, todo.Title.Length);
        Assert.Throws<TodoValidationException>(() => todo.Title = new string('a', 201));
    }

    [Fact]
    public void Description_length_limit_is_2000()
    {
        var todo = new Todo(1, "t", new string('d', 2000), Now);

        Assert.Throws<TodoValidationException>(() => todo.Description = new string('d', 2001));
        Assert.Equal(2000, todo.Description.Length);
    }

    [Fact]
    public void Title_setter_trims()
    {
        var todo = new Todo(1, "old", "", Now);

        todo.Title = "  new  ";

        Assert.Equal("new", todo.Title);
    }
}
