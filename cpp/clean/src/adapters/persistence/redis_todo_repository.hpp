#pragma once

#include <mutex>
#include <string>

#include "adapters/persistence/resp_client.hpp"
#include "usecases/todo_repository.hpp"

// Adapter implementing the TodoRepository port with Redis. Key layout
// follows API.md:
//   <prefix>next_id    string      INCR allocates an id
//   <prefix>todo:<id>  string      the todo as JSON
//   <prefix>ids        sorted set  member and score = id
class RedisTodoRepository final : public TodoRepository {
public:
    // Connects and sends PING so a wrong URL fails at startup. Throws StorageError.
    RedisTodoRepository(RedisEndpoint endpoint, std::string prefix);

    std::vector<Todo> list() const override;
    std::optional<Todo> find(std::int64_t id) const override;
    Todo add(Todo todo) override;
    bool update(const Todo& todo) override;
    bool remove(std::int64_t id) override;

private:
    std::string todo_key(std::int64_t id) const;
    std::string ids_key() const;
    std::string next_id_key() const;

    // One connection shared by all request threads; the mutex keeps one
    // command's request and reply together on the socket.
    mutable std::mutex mu_;
    mutable RespClient client_;
    std::string prefix_;
};
