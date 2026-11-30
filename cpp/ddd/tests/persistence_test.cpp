// Plain-assert tests for the SQLite and Redis repositories. The same contract
// check runs against each one. Redis tests are skipped when the server at
// REDIS_URL (default redis://localhost:6380) is not reachable.
#undef NDEBUG
#include <unistd.h>

#include <cassert>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>

#include "todo/domain/todo.hpp"
#include "todo/infrastructure/persistence/redis_todo_repository.hpp"
#include "todo/infrastructure/persistence/resp_client.hpp"
#include "todo/infrastructure/persistence/sqlite_todo_repository.hpp"
#include "todo/infrastructure/persistence/storage_error.hpp"
#include "todo/infrastructure/persistence/todo_record.hpp"

using namespace std::chrono;
using namespace todo::domain;
using namespace todo::infrastructure;

template <typename E, typename F>
bool throws(F&& f) {
    try {
        f();
    } catch (const E&) {
        return true;
    }
    return false;
}

// Stores keep second precision, so use whole-second timestamps.
const Timestamp kCreated = sys_days{2026y / 11 / 26} + 10h;
const Timestamp kUpdated = kCreated + 90s;

Todo make_todo(TodoRepository& repo, const std::string& title, const std::string& description = "") {
    return Todo::reconstitute(repo.next_id(), Title(title), Description(description), false,
                              kCreated, kCreated);
}

bool same(const Todo& a, const Todo& b) {
    return a.id() == b.id() && a.title() == b.title() && a.description() == b.description() &&
           a.is_completed() == b.is_completed() && a.created_at() == b.created_at() &&
           a.updated_at() == b.updated_at();
}

// Behavior every TodoRepository must have; the store starts empty.
void check_contract(TodoRepository& repo) {
    assert(repo.find_all().empty());
    assert(!repo.find_by_id(TodoId(1)));

    const Todo first = make_todo(repo, "Buy milk", "2% \"please\"\n\xC3\xA9");
    assert(first.id() == TodoId(1));
    repo.save(first);
    const auto loaded = repo.find_by_id(TodoId(1));
    assert(loaded && same(*loaded, first));
    // A restored aggregate carries no events.
    assert(Todo(*loaded).pull_events().empty());

    const Todo second = make_todo(repo, "Walk dog");
    assert(second.id() == TodoId(2));
    repo.save(second);
    const auto all = repo.find_all();
    assert(all.size() == 2 && all[0].id() == TodoId(1) && all[1].id() == TodoId(2));

    // save() on an existing id replaces it.
    const Todo changed = Todo::reconstitute(TodoId(1), Title("Buy oat milk"),
                                            first.description(), true, kCreated, kUpdated);
    repo.save(changed);
    assert(same(*repo.find_by_id(TodoId(1)), changed));
    assert(repo.find_all().size() == 2);

    repo.remove(TodoId(1));
    assert(!repo.find_by_id(TodoId(1)));
    repo.remove(TodoId(1));  // removing a missing id is a no-op
    assert(repo.find_all().size() == 1);

    assert(repo.next_id() == TodoId(3));  // ids never reused
}

void test_codecs() {
    assert(format_timestamp(kCreated) == "2026-11-26T10:00:00Z");
    assert(parse_timestamp("2026-11-26T10:00:00Z") == kCreated);
    assert(throws<StorageError>([] { parse_timestamp("2026-02-30T10:00:00Z"); }));

    const Todo t = Todo::reconstitute(TodoId(42), Title("Say \"hi\""),
                                      Description("line\none \xC3\xA9"), true, kCreated, kUpdated);
    assert(same(todo_from_json(todo_to_json(t)), t));
    assert(throws<StorageError>([] { todo_from_json("{\"id\":1}"); }));
    // Stored data that breaks a domain rule is a storage fault, not bad input.
    assert(throws<StorageError>([] {
        todo_from_json(R"({"id":1,"title":" ","description":"","completed":false,)"
                       R"("created_at":"2026-11-26T10:00:00Z","updated_at":"2026-11-26T10:00:00Z"})");
    }));

    const RedisEndpoint ep = parse_redis_url("redis://localhost:6380");
    assert(ep.host == "localhost" && ep.port == 6380);
    assert(throws<std::invalid_argument>([] { parse_redis_url("localhost:6380"); }));
}

void test_sqlite_in_memory() {
    SqliteTodoRepository repo(":memory:");
    check_contract(repo);
}

void test_sqlite_survives_reopen() {
    const std::string path = "/tmp/todo_ddd_test_" + std::to_string(::getpid()) + ".db";
    std::remove(path.c_str());
    {
        SqliteTodoRepository repo(path);
        repo.save(make_todo(repo, "Keep me"));
        const Todo gone = make_todo(repo, "Delete me");
        repo.save(gone);
        repo.remove(gone.id());
    }
    {
        SqliteTodoRepository repo(path);
        assert(repo.find_by_id(TodoId(1))->title().value() == "Keep me");
        assert(repo.next_id() == TodoId(3));  // id 2 stays retired
    }
    std::remove(path.c_str());
}

void test_redis() {
    const char* url_env = std::getenv("REDIS_URL");
    const RedisEndpoint endpoint = parse_redis_url(url_env ? url_env : "redis://localhost:6380");
    const std::string prefix = "todos:cpp:ddd:test:" + std::to_string(::getpid()) + ":";

    std::unique_ptr<RedisTodoRepository> repo;
    try {
        repo = std::make_unique<RedisTodoRepository>(endpoint, prefix);
    } catch (const StorageError& e) {
        std::cout << "skipping redis tests: " << e.what() << '\n';
        return;
    }
    check_contract(*repo);

    // A new instance with the same prefix sees the same data and counter.
    repo = std::make_unique<RedisTodoRepository>(endpoint, prefix);
    assert(repo->find_by_id(TodoId(2))->title().value() == "Walk dog");
    assert(repo->next_id() == TodoId(4));

    RespClient cleanup(endpoint);
    cleanup.command({"DEL", prefix + "next_id", prefix + "ids", prefix + "todo:1",
                     prefix + "todo:2"});
    std::cout << "redis tests ran\n";
}

int main() {
    test_codecs();
    test_sqlite_in_memory();
    test_sqlite_survives_reopen();
    test_redis();
    std::cout << "all persistence tests passed\n";
}
