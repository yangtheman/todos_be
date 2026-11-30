#pragma once

#include <cstdint>
#include <map>
#include <mutex>

#include "todo/domain/todo_repository.hpp"

namespace todo::infrastructure {

// Implements the domain's repository interface with a std::map of aggregate
// copies. The mutex makes it safe to share across connection threads.
class InMemoryTodoRepository final : public domain::TodoRepository {
public:
    domain::TodoId next_id() override;
    std::optional<domain::Todo> find_by_id(domain::TodoId id) const override;
    std::vector<domain::Todo> find_all() const override;
    void save(const domain::Todo& todo) override;
    void remove(domain::TodoId id) override;

private:
    mutable std::mutex mu_;  // mutable so const readers can lock it
    std::map<std::int64_t, domain::Todo> todos_;  // ordered by id
    std::int64_t last_id_ = 0;
};

}  // namespace todo::infrastructure
