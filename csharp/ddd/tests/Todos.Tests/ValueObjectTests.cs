using Todos.Domain;
using Xunit;

namespace Todos.Tests;

public class ValueObjectTests
{
    [Fact]
    public void Title_is_trimmed()
    {
        Assert.Equal("Buy milk", new Title("  Buy milk  ").Value);
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    public void Blank_title_cannot_exist(string value)
    {
        Assert.Throws<TodoValidationException>(() => new Title(value));
    }

    [Fact]
    public void Title_length_limit_is_200()
    {
        Assert.Equal(200, new Title(new string('a', 200)).Value.Length);
        Assert.Throws<TodoValidationException>(() => new Title(new string('a', 201)));
    }

    [Fact]
    public void Titles_with_same_value_are_equal()
    {
        Assert.Equal(new Title("Buy milk"), new Title(" Buy milk "));
    }

    [Fact]
    public void Description_length_limit_is_2000()
    {
        Assert.Equal(2000, new Description(new string('d', 2000)).Value.Length);
        Assert.Throws<TodoValidationException>(() => new Description(new string('d', 2001)));
    }

    [Theory]
    [InlineData(0L)]
    [InlineData(-1L)]
    public void TodoId_must_be_positive(long value)
    {
        Assert.Throws<TodoValidationException>(() => new TodoId(value));
    }
}
