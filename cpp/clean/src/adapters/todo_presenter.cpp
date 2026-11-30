#include "adapters/todo_presenter.hpp"

#include <chrono>
#include <format>

#include "adapters/json.hpp"

namespace {

// RFC 3339 in UTC with second precision, e.g. 2026-11-26T10:00:00Z.
std::string rfc3339(Timestamp t) {
    return std::format("{:%FT%TZ}", std::chrono::floor<std::chrono::seconds>(t));
}

}  // namespace

std::string present_todo(const TodoOutput& t) {
    return std::format(
        R"({{"id":{},"title":{},"description":{},"completed":{},"created_at":"{}","updated_at":"{}"}})",
        t.id, json::quote(t.title), json::quote(t.description), t.completed ? "true" : "false",
        rfc3339(t.created_at), rfc3339(t.updated_at));
}

std::string present_todos(const std::vector<TodoOutput>& todos) {
    std::string out = "[";
    for (std::size_t i = 0; i < todos.size(); ++i) {
        if (i > 0) out += ',';
        out += present_todo(todos[i]);
    }
    out += ']';
    return out;
}

std::string present_error(std::string_view message) {
    return R"({"error":)" + json::quote(message) + "}";
}
