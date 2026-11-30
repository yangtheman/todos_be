#include "todo/infrastructure/persistence/redis_todo_repository.hpp"

#include <charconv>
#include <utility>

#include "todo/infrastructure/persistence/storage_error.hpp"
#include "todo/infrastructure/persistence/todo_record.hpp"

namespace todo::infrastructure {
namespace {

using domain::Todo;
using domain::TodoId;
using Kind = RespReply::Kind;

// Runs commands inside MULTI/EXEC so they apply together, and returns the
// reply of each queued command.
std::vector<RespReply> transaction(RespClient& client, std::vector<std::vector<std::string>> cmds) {
    cmds.insert(cmds.begin(), std::vector<std::string>{"MULTI"});
    cmds.push_back({"EXEC"});
    std::vector<RespReply> replies = client.pipeline(cmds);
    for (const RespReply& r : replies) {
        if (r.kind == Kind::Error) throw StorageError("redis: " + r.text);
    }
    RespReply& exec = replies.back();
    if (exec.kind != Kind::Array) throw StorageError("redis: transaction aborted");
    for (const RespReply& r : exec.elements) {
        if (r.kind == Kind::Error) throw StorageError("redis: " + r.text);
    }
    return std::move(exec.elements);
}

std::int64_t to_id(const std::string& s) {
    std::int64_t id = 0;
    const auto [end, ec] = std::from_chars(s.data(), s.data() + s.size(), id);
    if (ec != std::errc{} || end != s.data() + s.size()) throw StorageError("redis: bad id " + s);
    return id;
}

}  // namespace

RedisTodoRepository::RedisTodoRepository(RedisEndpoint endpoint, std::string prefix)
    : client_(std::move(endpoint)), prefix_(std::move(prefix)) {
    client_.command({"PING"});
}

std::string RedisTodoRepository::todo_key(std::int64_t id) const {
    return prefix_ + "todo:" + std::to_string(id);
}
std::string RedisTodoRepository::ids_key() const { return prefix_ + "ids"; }
std::string RedisTodoRepository::next_id_key() const { return prefix_ + "next_id"; }

TodoId RedisTodoRepository::next_id() {
    std::lock_guard lock(mu_);
    // INCR is atomic and the counter never goes down, so ids are never reused.
    return TodoId(client_.command({"INCR", next_id_key()}).integer);
}

std::optional<Todo> RedisTodoRepository::find_by_id(TodoId id) const {
    std::lock_guard lock(mu_);
    const RespReply value = client_.command({"GET", todo_key(id.value())});
    if (value.kind == Kind::Nil) return std::nullopt;
    return todo_from_json(value.text);
}

std::vector<Todo> RedisTodoRepository::find_all() const {
    std::lock_guard lock(mu_);
    const RespReply ids = client_.command({"ZRANGE", ids_key(), "0", "-1"});
    if (ids.elements.empty()) return {};

    std::vector<std::string> mget{"MGET"};
    for (const RespReply& id : ids.elements) mget.push_back(todo_key(to_id(id.text)));
    const RespReply values = client_.command(mget);

    std::vector<Todo> out;
    for (const RespReply& v : values.elements) {
        // Nil only if another client deleted the key between ZRANGE and MGET.
        if (v.kind == Kind::Bulk) out.push_back(todo_from_json(v.text));
    }
    return out;
}

void RedisTodoRepository::save(const Todo& todo) {
    std::lock_guard lock(mu_);
    const std::string id = std::to_string(todo.id().value());
    transaction(client_, {{"SET", todo_key(todo.id().value()), todo_to_json(todo)},
                          {"ZADD", ids_key(), id, id}});
}

void RedisTodoRepository::remove(TodoId id) {
    std::lock_guard lock(mu_);
    transaction(client_, {{"DEL", todo_key(id.value())},
                          {"ZREM", ids_key(), std::to_string(id.value())}});
}

}  // namespace todo::infrastructure
