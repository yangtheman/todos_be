// Composition root: the only file that names every concrete type and wires
// them together. It is also the only place that knows which store is in use.

#include <charconv>
#include <cstdint>
#include <cstdlib>
#include <exception>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>
#include <string_view>

#include "adapters/in_memory_todo_repository.hpp"
#include "adapters/persistence/redis_todo_repository.hpp"
#include "adapters/persistence/sqlite_todo_repository.hpp"
#include "adapters/todo_controller.hpp"
#include "frameworks/http_server.hpp"

namespace {

std::string env_or(const char* name, std::string_view fallback) {
    const char* value = std::getenv(name);
    return std::string(value != nullptr && *value != '\0' ? value : fallback);
}

// Picks the TodoRepository implementation from STORAGE. Throws on an unknown
// value or a store that cannot be opened.
std::unique_ptr<TodoRepository> make_repository() {
    const std::string storage = env_or("STORAGE", "memory");
    if (storage == "memory") return std::make_unique<InMemoryTodoRepository>();
    if (storage == "sqlite") {
        return std::make_unique<SqliteTodoRepository>(env_or("SQLITE_PATH", "todos.db"));
    }
    if (storage == "redis") {
        return std::make_unique<RedisTodoRepository>(
            parse_redis_url(env_or("REDIS_URL", "redis://localhost:6380")),
            env_or("REDIS_PREFIX", "todos:cpp:clean:"));
    }
    throw std::invalid_argument("unknown STORAGE \"" + storage +
                                "\": expected memory, sqlite, or redis");
}

}  // namespace

int main() {
    std::uint16_t port = 8501;
    if (const char* env = std::getenv("PORT"); env != nullptr && *env != '\0') {
        const std::string_view s(env);
        const auto [end, ec] = std::from_chars(s.data(), s.data() + s.size(), port);
        if (ec != std::errc{} || end != s.data() + s.size() || port == 0) {
            std::cerr << "invalid PORT: " << s << '\n';
            return 1;
        }
    }

    std::unique_ptr<TodoRepository> repo;
    try {
        repo = make_repository();
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
    std::cout << "storage: " << env_or("STORAGE", "memory") << std::endl;

    ListTodos list(*repo);
    GetTodo get(*repo);
    CreateTodo create(*repo);
    UpdateTodo update(*repo);
    DeleteTodo remove(*repo);
    TodoController controller(list, get, create, update, remove);

    try {
        serve(port, [&controller](const HttpRequest& req) { return controller.handle(req); });
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
