#pragma once

#include <chrono>
#include <vector>

#include "todo/domain/events.hpp"
#include "todo/domain/value_objects.hpp"

namespace todo::domain {

using Timestamp = std::chrono::system_clock::time_point;

// Aggregate root. State changes only through the behavior methods below;
// there are no setters. Each method that changes state records an event.
class Todo {
public:
    static Todo create(TodoId id, Title title, Description description);
    // Rebuilds a Todo that already exists in storage, with its saved state and
    // timestamps. Records no events: nothing new happened to it.
    static Todo reconstitute(TodoId id, Title title, Description description, bool completed,
                             Timestamp created_at, Timestamp updated_at);

    void rename(Title title);
    void change_description(Description description);
    void complete();
    void reopen();
    // Records TodoDeleted. The repository removes the aggregate afterwards.
    void mark_deleted();

    TodoId id() const { return id_; }
    const Title& title() const { return title_; }
    const Description& description() const { return description_; }
    bool is_completed() const { return completed_; }
    Timestamp created_at() const { return created_at_; }
    Timestamp updated_at() const { return updated_at_; }

    // Returns the events recorded since the last call and clears them.
    std::vector<DomainEvent> pull_events();

private:
    Todo(TodoId id, Title title, Description description, Timestamp now);
    void touch();

    TodoId id_;
    Title title_;
    Description description_;
    bool completed_ = false;
    Timestamp created_at_;
    Timestamp updated_at_;
    std::vector<DomainEvent> events_;
};

}  // namespace todo::domain
