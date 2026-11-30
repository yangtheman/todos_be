#include "todo/infrastructure/http/todo_http_handler.hpp"

#include <charconv>
#include <chrono>
#include <cstdint>
#include <format>
#include <optional>
#include <string_view>

#include "todo/domain/errors.hpp"
#include "todo/infrastructure/http/json.hpp"

namespace todo::infrastructure {
namespace {

using application::CreateTodoCommand;
using application::UpdateTodoCommand;
using domain::Todo;

constexpr std::string_view kCollection = "/todos";
constexpr std::string_view kItemPrefix = "/todos/";

// RFC 3339 in UTC with second precision, e.g. 2026-11-26T10:00:00Z.
std::string rfc3339(domain::Timestamp t) {
    return std::format("{:%FT%TZ}", std::chrono::floor<std::chrono::seconds>(t));
}

std::string to_json(const Todo& t) {
    return std::format(
        R"({{"id":{},"title":{},"description":{},"completed":{},"created_at":"{}","updated_at":"{}"}})",
        t.id().value(), json::quote(t.title().value()), json::quote(t.description().value()),
        t.is_completed() ? "true" : "false", rfc3339(t.created_at()), rfc3339(t.updated_at()));
}

std::string to_json(const std::vector<Todo>& todos) {
    std::string out = "[";
    for (std::size_t i = 0; i < todos.size(); ++i) {
        if (i > 0) out += ',';
        out += to_json(todos[i]);
    }
    out += ']';
    return out;
}

HttpResponse error(int status, std::string_view message) {
    return {status, R"({"error":)" + json::quote(message) + "}"};
}

// Accepts only a positive decimal integer that fits in int64.
std::optional<std::int64_t> parse_id(std::string_view s) {
    if (s.empty() || s.front() < '0' || s.front() > '9') return std::nullopt;
    std::int64_t id = 0;
    const auto [end, ec] = std::from_chars(s.data(), s.data() + s.size(), id);
    if (ec != std::errc{} || end != s.data() + s.size() || id <= 0) return std::nullopt;
    return id;
}

}  // namespace

HttpResponse TodoHttpHandler::handle(const HttpRequest& req) {
    // Exceptions carry the error kind; this is the one place that maps them
    // to HTTP status codes.
    try {
        if (req.path == kCollection) {
            if (req.method == "GET") return {200, to_json(service_.list_todos())};
            if (req.method == "POST") {
                const json::Object body = json::parse_object(req.body);
                const auto title = json::get_string(body, "title");
                if (!title) return error(400, "title is required");
                const auto description = json::get_string(body, "description");
                const CreateTodoCommand cmd{*title, description.value_or("")};
                return {201, to_json(service_.create_todo(cmd))};
            }
            return error(405, "method not allowed");
        }

        if (req.path.starts_with(kItemPrefix)) {
            const auto id = parse_id(std::string_view(req.path).substr(kItemPrefix.size()));
            if (!id) return error(400, "id must be a positive integer");

            if (req.method == "GET") return {200, to_json(service_.get_todo(*id))};
            if (req.method == "PATCH") {
                const json::Object body = json::parse_object(req.body);
                UpdateTodoCommand cmd;
                cmd.id = *id;
                cmd.title = json::get_string(body, "title");
                cmd.description = json::get_string(body, "description");
                cmd.completed = json::get_bool(body, "completed");
                return {200, to_json(service_.update_todo(cmd))};
            }
            if (req.method == "DELETE") {
                service_.delete_todo(*id);
                return {204, ""};
            }
            return error(405, "method not allowed");
        }

        return error(404, "route not found");
    } catch (const json::ParseError& e) {
        return error(400, std::string("malformed JSON: ") + e.what());
    } catch (const json::TypeError& e) {
        return error(400, e.what());
    } catch (const domain::DomainError& e) {
        return error(400, e.what());
    } catch (const domain::TodoNotFound& e) {
        return error(404, e.what());
    }
}

}  // namespace todo::infrastructure
