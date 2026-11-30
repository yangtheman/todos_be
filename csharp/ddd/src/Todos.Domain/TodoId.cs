using System.Globalization;

namespace Todos.Domain;

// Value object: identity of a Todo aggregate. Always positive.
public readonly record struct TodoId
{
    public TodoId(long value)
    {
        if (value <= 0)
        {
            throw new TodoValidationException("id must be a positive integer");
        }
        Value = value;
    }

    public long Value { get; }

    public override string ToString() => Value.ToString(CultureInfo.InvariantCulture);
}
