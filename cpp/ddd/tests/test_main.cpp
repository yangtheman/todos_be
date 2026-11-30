// Plain-assert tests for the value objects, the Todo aggregate, and the
// application service. Keep asserts active even if a build passes -DNDEBUG.
#undef NDEBUG
#include <cassert>
#include <iostream>
#include <string>
#include <variant>
#include <vector>

#include "todo/application/todo_application_service.hpp"
#include "todo/domain/errors.hpp"
#include "todo/domain/todo.hpp"
#include "todo/domain/value_objects.hpp"
#include "todo/infrastructure/in_memory_todo_repository.hpp"

using namespace todo::domain;
using namespace todo::application;

template <typename E, typename F>
bool throws(F&& f) {
    try {
        f();
    } catch (const E&) {
        return true;
    }
    return false;
}

// Test double that keeps published events for inspection.
struct RecordingPublisher : EventPublisher {
    std::vector<DomainEvent> events;
    void publish(const std::vector<DomainEvent>& batch) override {
        events.insert(events.end(), batch.begin(), batch.end());
    }
};

void test_value_objects() {
    assert(Title("  Buy milk  ").value() == "Buy milk");
    assert(throws<DomainError>([] { Title("   "); }));
    assert(Title(std::string(200, 'a')).value().size() == 200);
    assert(throws<DomainError>([] { Title(std::string(201, 'a')); }));
    std::string accented;  // 200 two-byte characters is still 200 characters
    for (int i = 0; i < 200; ++i) accented += "\xC3\xA9";
    assert(Title(accented).value() == accented);

    assert(Description().value().empty());
    assert(throws<DomainError>([] { Description(std::string(2001, 'x')); }));

    assert(throws<DomainError>([] { TodoId(0); }));
    assert(TodoId(7) == TodoId(7));
}

void test_aggregate() {
    Todo todo = Todo::create(TodoId(1), Title("Buy milk"), Description());
    assert(!todo.is_completed());
    assert(std::holds_alternative<TodoCreated>(todo.pull_events().at(0)));
    assert(todo.pull_events().empty());  // pull clears

    todo.complete();
    assert(todo.is_completed());
    todo.complete();  // already done: no second event
    auto events = todo.pull_events();
    assert(events.size() == 1 && std::holds_alternative<TodoCompleted>(events[0]));

    todo.reopen();
    assert(!todo.is_completed());
    assert(std::holds_alternative<TodoReopened>(todo.pull_events().at(0)));

    todo.rename(Title("Buy oat milk"));
    events = todo.pull_events();
    const auto& renamed = std::get<TodoRenamed>(events.at(0));
    assert(renamed.old_title == "Buy milk" && renamed.new_title == "Buy oat milk");
}

void test_application_service() {
    todo::infrastructure::InMemoryTodoRepository repo;
    RecordingPublisher publisher;
    TodoApplicationService service(repo, publisher);

    const Todo created = service.create_todo({"Buy milk", "2% please"});
    assert(created.id() == TodoId(1));

    UpdateTodoCommand complete;
    complete.id = 1;
    complete.completed = true;
    const Todo done = service.update_todo(complete);
    assert(done.is_completed());
    assert(done.title().value() == "Buy milk");
    assert(repo.find_by_id(TodoId(1))->is_completed());

    assert(publisher.events.size() == 2);
    assert(std::holds_alternative<TodoCreated>(publisher.events[0]));
    assert(std::holds_alternative<TodoCompleted>(publisher.events[1]));

    // An invalid field rejects the whole update; nothing is saved or published.
    UpdateTodoCommand bad;
    bad.id = 1;
    bad.title = "";
    bad.completed = false;
    assert(throws<DomainError>([&] { service.update_todo(bad); }));
    assert(repo.find_by_id(TodoId(1))->is_completed());
    assert(publisher.events.size() == 2);

    UpdateTodoCommand missing;
    missing.id = 999;
    assert(throws<TodoNotFound>([&] { service.update_todo(missing); }));

    service.delete_todo(1);
    assert(std::holds_alternative<TodoDeleted>(publisher.events.back()));
    assert(throws<TodoNotFound>([&] { service.get_todo(1); }));
    assert(service.create_todo({"Next", ""}).id() == TodoId(2));  // ids not reused
}

int main() {
    test_value_objects();
    test_aggregate();
    test_application_service();
    std::cout << "all tests passed\n";
}
