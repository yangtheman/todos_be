namespace Todos.Domain;

// Entity. Holds the enterprise rules for a todo (title and description limits)
// and knows nothing about HTTP, JSON, or storage.
public sealed class Todo
{
    public const int MaxTitleLength = 200;
    public const int MaxDescriptionLength = 2000;

    private string _title;
    private string _description;

    public Todo(long id, string title, string description, DateTime createdAt)
    {
        Id = id;
        _title = NormalizeTitle(title);
        _description = CheckDescription(description);
        CreatedAt = createdAt;
        UpdatedAt = createdAt;
    }

    public long Id { get; }

    public string Title
    {
        get => _title;
        set => _title = NormalizeTitle(value);
    }

    public string Description
    {
        get => _description;
        set => _description = CheckDescription(value);
    }

    public bool Completed { get; set; }

    public DateTime CreatedAt { get; }

    public DateTime UpdatedAt { get; set; }

    // Returns the trimmed title or throws if it breaks the title rule.
    public static string NormalizeTitle(string title)
    {
        var trimmed = title.Trim();
        if (trimmed.Length == 0)
        {
            throw new TodoValidationException("title must not be blank");
        }
        if (trimmed.Length > MaxTitleLength)
        {
            throw new TodoValidationException($"title must be at most {MaxTitleLength} characters");
        }
        return trimmed;
    }

    // Returns the description unchanged or throws if it is too long.
    public static string CheckDescription(string description)
    {
        if (description.Length > MaxDescriptionLength)
        {
            throw new TodoValidationException($"description must be at most {MaxDescriptionLength} characters");
        }
        return description;
    }
}
