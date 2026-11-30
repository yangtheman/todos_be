// Plain-assert tests for the entity rules and the UpdateTodo use case.
// Keep asserts active even if a build passes -DNDEBUG.
#undef NDEBUG
#include <cassert>
#include <iostream>
#include <string>

#include "adapters/in_memory_todo_repository.hpp"
#include "entities/todo.hpp"
#include "usecases/create_todo.hpp"
#include "usecases/errors.hpp"
#include "usecases/update_todo.hpp"

template <typename E, typename F>
bool throws(F&& f) {
    try {
        f();
    } catch (const E&) {
        return true;
    }
    return false;
}

void test_title_rules() {
    assert(validated_title("  Buy milk  ") == "Buy milk");
    assert(throws<ValidationError>([] { validated_title("   "); }));
    assert(throws<ValidationError>([] { validated_title(""); }));
    assert(validated_title(std::string(200, 'a')).size() == 200);
    assert(throws<ValidationError>([] { validated_title(std::string(201, 'a')); }));
    // 200 two-byte characters (400 bytes) is still 200 characters.
    std::string accented;
    for (int i = 0; i < 200; ++i) accented += "\xC3\xA9";
    assert(validated_title(accented) == accented);
}

void test_description_rules() {
    assert(validated_description("") == "");
    assert(validated_description(std::string(2000, 'x')).size() == 2000);
    assert(throws<ValidationError>([] { validated_description(std::string(2001, 'x')); }));
}

void test_update_todo() {
    InMemoryTodoRepository repo;
    CreateTodo create(repo);
    UpdateTodo update(repo);

    const TodoOutput created = create.execute({"Buy milk", "2% please"});
    assert(created.id == 1);
    assert(!created.completed);

    UpdateTodoInput complete;
    complete.id = created.id;
    complete.completed = true;
    const TodoOutput done = update.execute(complete);
    assert(done.completed);
    assert(done.title == "Buy milk");
    assert(done.description == "2% please");
    assert(done.updated_at >= created.updated_at);

    UpdateTodoInput blank;
    blank.id = created.id;
    blank.title = " ";
    assert(throws<ValidationError>([&] { update.execute(blank); }));
    assert(repo.find(created.id)->title == "Buy milk");  // unchanged after failure

    UpdateTodoInput missing;
    missing.id = 999;
    missing.completed = true;
    assert(throws<NotFoundError>([&] { update.execute(missing); }));
}

int main() {
    test_title_rules();
    test_description_rules();
    test_update_todo();
    std::cout << "all tests passed\n";
}
