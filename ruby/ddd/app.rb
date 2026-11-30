# Entry point: picks the repository from STORAGE, wires the todo context's
# infrastructure into its application service, and starts Puma.
$LOAD_PATH.unshift File.expand_path("lib", __dir__)
$stdout.sync = true

require "rackup"
require "todo/application/todo_application_service"
require "todo/infrastructure/logging_event_publisher"
require "todo/infrastructure/http_api"

# Each branch requires its own repository, so a database gem is loaded only
# when that backend is chosen.
def build_repository
  case (storage = ENV.fetch("STORAGE", "memory"))
  when "memory"
    require "todo/infrastructure/in_memory_todo_repository"
    Todo::Infrastructure::InMemoryTodoRepository.new
  when "sqlite"
    require "todo/infrastructure/sqlite_todo_repository"
    Todo::Infrastructure::SqliteTodoRepository.new(ENV.fetch("SQLITE_PATH", "todos.db"))
  when "redis"
    require "todo/infrastructure/redis_todo_repository"
    Todo::Infrastructure::RedisTodoRepository.new(
      url: ENV.fetch("REDIS_URL", "redis://localhost:6380"),
      prefix: ENV.fetch("REDIS_PREFIX", "todos:ruby:ddd:")
    )
  else
    abort "unknown STORAGE #{storage.inspect}: expected memory, sqlite, or redis"
  end
end

service = Todo::Application::TodoApplicationService.new(
  repository: build_repository,
  publisher: Todo::Infrastructure::LoggingEventPublisher.new
)
app = Todo::Infrastructure::HttpApi.new(service:)

port = Integer(ENV.fetch("PORT", "8402"))
Rackup::Handler.get("puma").run(app, Host: "127.0.0.1", Port: port)
