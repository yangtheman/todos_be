#include "todo/infrastructure/logging_event_publisher.hpp"

#include <iostream>
#include <string>

namespace todo::infrastructure {
namespace {

using namespace todo::domain;

// One overload per event type; std::visit picks the matching one.
std::string describe(const TodoCreated& e) {
    return "TodoCreated id=" + std::to_string(e.id.value()) + " title=" + e.title;
}
std::string describe(const TodoRenamed& e) {
    return "TodoRenamed id=" + std::to_string(e.id.value()) + " from=" + e.old_title +
           " to=" + e.new_title;
}
std::string describe(const TodoCompleted& e) {
    return "TodoCompleted id=" + std::to_string(e.id.value());
}
std::string describe(const TodoReopened& e) {
    return "TodoReopened id=" + std::to_string(e.id.value());
}
std::string describe(const TodoDeleted& e) {
    return "TodoDeleted id=" + std::to_string(e.id.value());
}

}  // namespace

void LoggingEventPublisher::publish(const std::vector<DomainEvent>& events) {
    std::lock_guard lock(mu_);
    for (const DomainEvent& event : events) {
        std::cout << "event: " << std::visit([](const auto& e) { return describe(e); }, event)
                  << std::endl;
    }
}

}  // namespace todo::infrastructure
