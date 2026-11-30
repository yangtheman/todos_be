#pragma once

#include <cstdint>
#include <stdexcept>
#include <string>

// Thrown by use cases when the requested todo does not exist. Maps to HTTP 404.
struct NotFoundError : std::runtime_error {
    explicit NotFoundError(std::int64_t id)
        : std::runtime_error("todo " + std::to_string(id) + " not found") {}
};
