#include "adapters/todo_controller.hpp"

#include <charconv>
#include <cstdint>
#include <optional>
#include <string_view>

#include "adapters/json.hpp"
#include "adapters/todo_presenter.hpp"

namespace {

constexpr std::string_view kCollection = "/todos";
constexpr std::string_view kItemPrefix = "/todos/";

HttpResponse error(int status, std::string_view message) {
    return {status, present_error(message)};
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

HttpResponse TodoController::handle(const HttpRequest& req) {
    // Exceptions carry the error kind; this is the one place that maps them
    // to HTTP status codes.
    try {
        if (req.path == kCollection) {
            if (req.method == "GET") return {200, present_todos(list_.execute())};
            if (req.method == "POST") {
                const json::Object body = json::parse_object(req.body);
                const auto title = json::get_string(body, "title");
                if (!title) return error(400, "title is required");
                const auto description = json::get_string(body, "description");
                const CreateTodoInput in{*title, description.value_or("")};
                return {201, present_todo(create_.execute(in))};
            }
            return error(405, "method not allowed");
        }

        if (req.path.starts_with(kItemPrefix)) {
            const auto id = parse_id(std::string_view(req.path).substr(kItemPrefix.size()));
            if (!id) return error(400, "id must be a positive integer");

            if (req.method == "GET") return {200, present_todo(get_.execute(*id))};
            if (req.method == "PATCH") {
                const json::Object body = json::parse_object(req.body);
                UpdateTodoInput in;
                in.id = *id;
                in.title = json::get_string(body, "title");
                in.description = json::get_string(body, "description");
                in.completed = json::get_bool(body, "completed");
                return {200, present_todo(update_.execute(in))};
            }
            if (req.method == "DELETE") {
                remove_.execute(*id);
                return {204, ""};
            }
            return error(405, "method not allowed");
        }

        return error(404, "route not found");
    } catch (const json::ParseError& e) {
        return error(400, std::string("malformed JSON: ") + e.what());
    } catch (const json::TypeError& e) {
        return error(400, e.what());
    } catch (const ValidationError& e) {
        return error(400, e.what());
    } catch (const NotFoundError& e) {
        return error(404, e.what());
    }
}
