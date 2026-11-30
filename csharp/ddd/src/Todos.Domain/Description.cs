namespace Todos.Domain;

// Value object: free text of at most 2000 characters, empty by default.
public sealed record Description
{
    public const int MaxLength = 2000;

    public static readonly Description Empty = new("");

    public Description(string value)
    {
        if (value.Length > MaxLength)
        {
            throw new TodoValidationException($"description must be at most {MaxLength} characters");
        }
        Value = value;
    }

    public string Value { get; }

    public override string ToString() => Value;
}
