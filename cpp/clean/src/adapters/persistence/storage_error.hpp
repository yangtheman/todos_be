#pragma once

#include <stdexcept>

// A store failed (connection lost, SQL error, unreadable row). The controller
// does not catch it, so the HTTP server's catch-all answers 500.
struct StorageError : std::runtime_error {
    using std::runtime_error::runtime_error;
};
