#include "adapters/persistence/redis_todo_repository.hpp"

#include <charconv>
#include <utility>

#include "adapters/persistence/storage_error.hpp"
#include "adapters/persistence/todo_record.hpp"

namespace {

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

std::vector<Todo> RedisTodoRepository::list() const {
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

std::optional<Todo> RedisTodoRepository::find(std::int64_t id) const {
    std::lock_guard lock(mu_);
    const RespReply value = client_.command({"GET", todo_key(id)});
    if (value.kind == Kind::Nil) return std::nullopt;
    return todo_from_json(value.text);
}

Todo RedisTodoRepository::add(Todo todo) {
    std::lock_guard lock(mu_);
    // INCR is atomic and the counter never goes down, so ids are never reused.
    todo.id = client_.command({"INCR", next_id_key()}).integer;
    const std::string id = std::to_string(todo.id);
    transaction(client_, {{"SET", todo_key(todo.id), todo_to_json(todo)},
                          {"ZADD", ids_key(), id, id}});
    return todo;
}

bool RedisTodoRepository::update(const Todo& todo) {
    std::lock_guard lock(mu_);
    // XX: only overwrite an existing key. Redis replies Nil when the todo was
    // deleted, so a stale update cannot bring it back.
    const RespReply reply = client_.command({"SET", todo_key(todo.id), todo_to_json(todo), "XX"});
    return reply.kind == Kind::Status;
}

bool RedisTodoRepository::remove(std::int64_t id) {
    std::lock_guard lock(mu_);
    const auto replies =
        transaction(client_, {{"DEL", todo_key(id)}, {"ZREM", ids_key(), std::to_string(id)}});
    return replies.at(0).integer > 0;
}
