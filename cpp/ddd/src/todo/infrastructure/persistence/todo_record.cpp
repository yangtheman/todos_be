#include "todo/infrastructure/persistence/todo_record.hpp"

#include <charconv>
#include <chrono>
#include <cmath>
#include <format>
#include <limits>
#include <system_error>

#include "todo/domain/errors.hpp"
#include "todo/infrastructure/http/json.hpp"
#include "todo/infrastructure/persistence/storage_error.hpp"

namespace todo::infrastructure {
namespace {

// Reads a fixed-width unsigned decimal field from a timestamp.
int read_field(std::string_view s, std::size_t pos, std::size_t len) {
    int value = 0;
    const char* first = s.data() + pos;
    const char* last = first + len;
    const auto [end, ec] = std::from_chars(first, last, value);
    if (ec != std::errc{} || end != last || value < 0) {
        throw StorageError("bad timestamp: " + std::string(s));
    }
    return value;
}

template <typename T>
const T& field(const json::Object& obj, std::string_view key) {
    const auto it = obj.find(key);
    if (it == obj.end()) throw StorageError("stored todo has no " + std::string(key));
    const T* value = std::get_if<T>(&it->second);
    if (value == nullptr) throw StorageError("stored todo has wrong type for " + std::string(key));
    return *value;
}

}  // namespace

std::string format_timestamp(domain::Timestamp t) {
    return std::format("{:%FT%TZ}", std::chrono::floor<std::chrono::seconds>(t));
}

domain::Timestamp parse_timestamp(std::string_view s) {
    // Layout: YYYY-MM-DDTHH:MM:SSZ
    if (s.size() != 20 || s[4] != '-' || s[7] != '-' || s[10] != 'T' || s[13] != ':' ||
        s[16] != ':' || s[19] != 'Z') {
        throw StorageError("bad timestamp: " + std::string(s));
    }
    using namespace std::chrono;
    const year_month_day date{year{read_field(s, 0, 4)},
                              month{static_cast<unsigned>(read_field(s, 5, 2))},
                              day{static_cast<unsigned>(read_field(s, 8, 2))}};
    const int h = read_field(s, 11, 2);
    const int m = read_field(s, 14, 2);
    const int sec = read_field(s, 17, 2);
    if (!date.ok() || h > 23 || m > 59 || sec > 59) {
        throw StorageError("bad timestamp: " + std::string(s));
    }
    return sys_days{date} + hours{h} + minutes{m} + seconds{sec};
}

domain::Todo restore_todo(std::int64_t id, const std::string& title, const std::string& description,
                          bool completed, domain::Timestamp created_at,
                          domain::Timestamp updated_at) {
    try {
        return domain::Todo::reconstitute(domain::TodoId(id), domain::Title(title),
                                          domain::Description(description), completed, created_at,
                                          updated_at);
    } catch (const domain::DomainError& e) {
        throw StorageError(std::string("stored todo is invalid: ") + e.what());
    }
}

std::string todo_to_json(const domain::Todo& t) {
    return std::format(
        R"({{"id":{},"title":{},"description":{},"completed":{},"created_at":"{}","updated_at":"{}"}})",
        t.id().value(), json::quote(t.title().value()), json::quote(t.description().value()),
        t.is_completed() ? "true" : "false", format_timestamp(t.created_at()),
        format_timestamp(t.updated_at()));
}

domain::Todo todo_from_json(std::string_view text) {
    json::Object obj;
    try {
        obj = json::parse_object(text);
    } catch (const json::ParseError& e) {
        throw StorageError(std::string("stored todo is not valid JSON: ") + e.what());
    }
    // The parser stores numbers as double; ids stay far below 2^53, where
    // every integer is exact.
    const double id = field<double>(obj, "id");
    if (id < 1 || id > static_cast<double>(std::numeric_limits<std::int64_t>::max()) ||
        std::trunc(id) != id) {
        throw StorageError("stored todo has a bad id");
    }
    return restore_todo(static_cast<std::int64_t>(id), field<std::string>(obj, "title"),
                        field<std::string>(obj, "description"), field<bool>(obj, "completed"),
                        parse_timestamp(field<std::string>(obj, "created_at")),
                        parse_timestamp(field<std::string>(obj, "updated_at")));
}

}  // namespace todo::infrastructure
