#pragma once

#include <stdexcept>

namespace todo::domain {

// A value object or aggregate rejected its input. Maps to HTTP 400.
struct DomainError : std::runtime_error {
    using std::runtime_error::runtime_error;
};

// No aggregate with the requested id. Maps to HTTP 404.
struct TodoNotFound : std::runtime_error {
    using std::runtime_error::runtime_error;
};

}  // namespace todo::domain
