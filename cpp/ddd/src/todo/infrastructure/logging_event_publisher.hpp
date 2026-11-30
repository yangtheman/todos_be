#pragma once

#include <mutex>

#include "todo/application/event_publisher.hpp"

namespace todo::infrastructure {

// Writes one line per event to stdout. A real system would send them to a
// message broker.
class LoggingEventPublisher final : public application::EventPublisher {
public:
    void publish(const std::vector<domain::DomainEvent>& events) override;

private:
    std::mutex mu_;  // keeps lines from different threads from interleaving
};

}  // namespace todo::infrastructure
