namespace Todos.Domain;

// Value object: a trimmed title of 1 to 200 characters. An invalid Title cannot be constructed.
public sealed record Title
{
    public const int MaxLength = 200;

    public Title(string value)
    {
        var trimmed = value.Trim();
        if (trimmed.Length == 0)
        {
            throw new TodoValidationException("title must not be blank");
        }
        if (trimmed.Length > MaxLength)
        {
            throw new TodoValidationException($"title must be at most {MaxLength} characters");
        }
        Value = trimmed;
    }

    public string Value { get; }

    public override string ToString() => Value;
}
