using System.Globalization;
using System.Text.Json;
using Microsoft.AspNetCore.Http;

namespace Todos.Infrastructure.Http;

// The request is malformed at the HTTP level (bad id, wrong JSON type, missing field).
public sealed class InvalidRequestException(string message) : Exception(message);

// Reads and type-checks request input by hand, so every failure becomes a
// 400 with {"error": ...} instead of the framework's default binding errors.
public static class RequestJson
{
    public static long ParseId(string raw)
    {
        if (!long.TryParse(raw, NumberStyles.None, CultureInfo.InvariantCulture, out var id) || id <= 0)
        {
            throw new InvalidRequestException("id must be a positive integer");
        }
        return id;
    }

    // Throws JsonException on malformed JSON, including an empty body.
    public static async Task<JsonElement> ReadObjectAsync(HttpRequest request)
    {
        using var document = await JsonDocument.ParseAsync(request.Body, cancellationToken: request.HttpContext.RequestAborted);
        if (document.RootElement.ValueKind != JsonValueKind.Object)
        {
            throw new InvalidRequestException("request body must be a JSON object");
        }
        // Clone so the element outlives the disposed document.
        return document.RootElement.Clone();
    }

    public static string RequiredString(JsonElement body, string name) =>
        OptionalString(body, name) ?? throw new InvalidRequestException($"{name} is required");

    // Returns null when the field is absent; throws when present with the wrong type.
    public static string? OptionalString(JsonElement body, string name)
    {
        if (!body.TryGetProperty(name, out var value))
        {
            return null;
        }
        if (value.ValueKind != JsonValueKind.String)
        {
            throw new InvalidRequestException($"{name} must be a string");
        }
        return value.GetString();
    }

    public static bool? OptionalBool(JsonElement body, string name)
    {
        if (!body.TryGetProperty(name, out var value))
        {
            return null;
        }
        return value.ValueKind switch
        {
            JsonValueKind.True => true,
            JsonValueKind.False => false,
            _ => throw new InvalidRequestException($"{name} must be a boolean"),
        };
    }
}
