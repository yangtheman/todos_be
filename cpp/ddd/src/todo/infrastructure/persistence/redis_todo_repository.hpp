#pragma once

#include <mutex>
#include <string>

#include "todo/domain/todo_repository.hpp"
#include "todo/infrastructure/persistence/resp_client.hpp"

namespace todo::infrastructure {

// Implements the domain's repository interface with Redis. Key layout
// follows API.md:
//   <prefix>next_id    string      INCR allocates an id
//   <prefix>todo:<id>  string      the aggregate as JSON
//   <prefix>ids        sorted set  member and score = id
class RedisTodoRepository final : public domain::TodoRepository {
public:
    // Connects and sends PING so a wrong URL fails at startup. Throws StorageError.
    RedisTodoRepository(RedisEndpoint endpoint, std::string prefix);

    domain::TodoId next_id() override;
    std::optional<domain::Todo> find_by_id(domain::TodoId id) const override;
    std::vector<domain::Todo> find_all() const override;
    void save(const domain::Todo& todo) override;
    void remove(domain::TodoId id) override;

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

}  // namespace todo::infrastructure
