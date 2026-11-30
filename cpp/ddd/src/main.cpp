// Entry point: builds the infrastructure, hands it to the application
// service, and starts the HTTP server. The only file that knows which store
// is in use.

#include <charconv>
#include <cstdint>
#include <cstdlib>
#include <exception>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>
#include <string_view>

#include "todo/application/todo_application_service.hpp"
#include "todo/infrastructure/http/http_server.hpp"
#include "todo/infrastructure/http/todo_http_handler.hpp"
#include "todo/infrastructure/in_memory_todo_repository.hpp"
#include "todo/infrastructure/logging_event_publisher.hpp"
#include "todo/infrastructure/persistence/redis_todo_repository.hpp"
#include "todo/infrastructure/persistence/sqlite_todo_repository.hpp"

namespace {

namespace infra = todo::infrastructure;

std::string env_or(const char* name, std::string_view fallback) {
    const char* value = std::getenv(name);
    return std::string(value != nullptr && *value != '\0' ? value : fallback);
}

// Picks the TodoRepository implementation from STORAGE. Throws on an unknown
// value or a store that cannot be opened.
std::unique_ptr<todo::domain::TodoRepository> make_repository() {
    const std::string storage = env_or("STORAGE", "memory");
    if (storage == "memory") return std::make_unique<infra::InMemoryTodoRepository>();
    if (storage == "sqlite") {
        return std::make_unique<infra::SqliteTodoRepository>(env_or("SQLITE_PATH", "todos.db"));
    }
    if (storage == "redis") {
        return std::make_unique<infra::RedisTodoRepository>(
            infra::parse_redis_url(env_or("REDIS_URL", "redis://localhost:6380")),
            env_or("REDIS_PREFIX", "todos:cpp:ddd:"));
    }
    throw std::invalid_argument("unknown STORAGE \"" + storage +
                                "\": expected memory, sqlite, or redis");
}

}  // namespace

int main() {
    std::uint16_t port = 8502;
    if (const char* env = std::getenv("PORT"); env != nullptr && *env != '\0') {
        const std::string_view s(env);
        const auto [end, ec] = std::from_chars(s.data(), s.data() + s.size(), port);
        if (ec != std::errc{} || end != s.data() + s.size() || port == 0) {
            std::cerr << "invalid PORT: " << s << '\n';
            return 1;
        }
    }

    std::unique_ptr<todo::domain::TodoRepository> repo;
    try {
        repo = make_repository();
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
    std::cout << "storage: " << env_or("STORAGE", "memory") << std::endl;

    infra::LoggingEventPublisher publisher;
    todo::application::TodoApplicationService service(*repo, publisher);
    infra::TodoHttpHandler handler(service);

    try {
        serve(port, [&handler](const HttpRequest& req) { return handler.handle(req); });
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
