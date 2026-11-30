// Plain-assert tests for the SQLite and Redis adapters. The same contract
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

#include "adapters/persistence/redis_todo_repository.hpp"
#include "adapters/persistence/resp_client.hpp"
#include "adapters/persistence/sqlite_todo_repository.hpp"
#include "adapters/persistence/storage_error.hpp"
#include "adapters/persistence/todo_record.hpp"

using namespace std::chrono;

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

Todo make_todo(std::string title, std::string description = "") {
    Todo t;
    t.title = std::move(title);
    t.description = std::move(description);
    t.created_at = kCreated;
    t.updated_at = kCreated;
    return t;
}

bool same(const Todo& a, const Todo& b) {
    return a.id == b.id && a.title == b.title && a.description == b.description &&
           a.completed == b.completed && a.created_at == b.created_at &&
           a.updated_at == b.updated_at;
}

// Behavior every TodoRepository must have; the store starts empty.
void check_contract(TodoRepository& repo) {
    assert(repo.list().empty());
    assert(!repo.find(1));

    const Todo first = repo.add(make_todo("Buy milk", "2% \"please\"\n\xC3\xA9"));
    assert(first.id == 1);
    assert(same(*repo.find(1), first));

    const Todo second = repo.add(make_todo("Walk dog"));
    assert(second.id == 2);
    const auto all = repo.list();
    assert(all.size() == 2 && all[0].id == 1 && all[1].id == 2);

    Todo changed = first;
    changed.completed = true;
    changed.title = "Buy oat milk";
    changed.updated_at = kUpdated;
    assert(repo.update(changed));
    assert(same(*repo.find(1), changed));

    Todo missing = make_todo("Ghost");
    missing.id = 999;
    assert(!repo.update(missing));
    assert(!repo.find(999));

    assert(repo.remove(1));
    assert(!repo.remove(1));
    assert(!repo.find(1));
    assert(!repo.update(changed));  // a deleted todo is not brought back

    assert(repo.add(make_todo("Third")).id == 3);  // ids never reused
    assert(repo.list().size() == 2);
}

void test_timestamp_codec() {
    assert(format_timestamp(kCreated) == "2026-11-26T10:00:00Z");
    assert(parse_timestamp("2026-11-26T10:00:00Z") == kCreated);
    assert(format_timestamp(kCreated + 999ms) == "2026-11-26T10:00:00Z");
    assert(throws<StorageError>([] { parse_timestamp("2026-11-26 10:00:00Z"); }));
    assert(throws<StorageError>([] { parse_timestamp("2026-02-30T10:00:00Z"); }));
    assert(throws<StorageError>([] { parse_timestamp("2026-11-26T24:00:00Z"); }));
}

void test_json_codec() {
    Todo t = make_todo("Say \"hi\"", "line\none \xC3\xA9");
    t.id = 42;
    t.completed = true;
    t.updated_at = kUpdated;
    assert(same(todo_from_json(todo_to_json(t)), t));
    assert(throws<StorageError>([] { todo_from_json("{\"id\":1}"); }));
    assert(throws<StorageError>([] { todo_from_json("not json"); }));
}

void test_redis_url() {
    const RedisEndpoint a = parse_redis_url("redis://localhost:6380");
    assert(a.host == "localhost" && a.port == 6380 && a.db == 0);
    const RedisEndpoint b = parse_redis_url("redis://cache/2");
    assert(b.host == "cache" && b.port == 6379 && b.db == 2);
    assert(throws<std::invalid_argument>([] { parse_redis_url("http://localhost:6380"); }));
    assert(throws<std::invalid_argument>([] { parse_redis_url("redis://localhost:x"); }));
}

void test_sqlite_in_memory() {
    SqliteTodoRepository repo(":memory:");
    check_contract(repo);
}

void test_sqlite_survives_reopen() {
    const std::string path = "/tmp/todo_clean_test_" + std::to_string(::getpid()) + ".db";
    std::remove(path.c_str());
    {
        SqliteTodoRepository repo(path);
        repo.add(make_todo("Keep me"));
        repo.remove(repo.add(make_todo("Delete me")).id);
    }
    {
        SqliteTodoRepository repo(path);
        assert(repo.find(1)->title == "Keep me");
        assert(repo.add(make_todo("After restart")).id == 3);  // id 2 stays retired
    }
    std::remove(path.c_str());
}

void test_redis() {
    const char* url_env = std::getenv("REDIS_URL");
    const RedisEndpoint endpoint = parse_redis_url(url_env ? url_env : "redis://localhost:6380");
    const std::string prefix = "todos:cpp:clean:test:" + std::to_string(::getpid()) + ":";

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
    assert(repo->find(2)->title == "Walk dog");
    assert(repo->add(make_todo("After restart")).id == 4);

    RespClient cleanup(endpoint);
    cleanup.command({"DEL", prefix + "next_id", prefix + "ids", prefix + "todo:1",
                     prefix + "todo:2", prefix + "todo:3", prefix + "todo:4"});
    std::cout << "redis tests ran\n";
}

int main() {
    test_timestamp_codec();
    test_json_codec();
    test_redis_url();
    test_sqlite_in_memory();
    test_sqlite_survives_reopen();
    test_redis();
    std::cout << "all persistence tests passed\n";
}
