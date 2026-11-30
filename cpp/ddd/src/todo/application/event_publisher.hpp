#pragma once

#include <vector>

#include "todo/domain/events.hpp"

namespace todo::application {

// Port for delivering domain events. Infrastructure decides where they go.
class EventPublisher {
public:
    virtual ~EventPublisher() = default;
    virtual void publish(const std::vector<domain::DomainEvent>& events) = 0;
};

}  // namespace todo::application
