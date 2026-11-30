using System.Globalization;

namespace Todos.Infrastructure.Persistence;

// Timestamp text used by the SQLite and Redis adapters: RFC 3339 in UTC with
// 7 fractional digits, so a stored DateTime reads back exactly as it was saved.
internal static class StoredTimestamp
{
    private const string Pattern = "yyyy-MM-dd'T'HH:mm:ss.fffffff'Z'";

    // Also accepts whole seconds, the format the HTTP API returns.
    private static readonly string[] ParsePatterns = [Pattern, "yyyy-MM-dd'T'HH:mm:ss'Z'"];

    public static string Format(DateTime value) =>
        value.ToUniversalTime().ToString(Pattern, CultureInfo.InvariantCulture);

    public static DateTime Parse(string text) =>
        DateTime.ParseExact(
            text,
            ParsePatterns,
            CultureInfo.InvariantCulture,
            DateTimeStyles.AssumeUniversal | DateTimeStyles.AdjustToUniversal);
}
