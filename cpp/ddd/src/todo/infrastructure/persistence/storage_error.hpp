#pragma once

#include <stdexcept>

namespace todo::infrastructure {

// A store failed (connection lost, SQL error, unreadable row). The HTTP
// handler does not catch it, so the server's catch-all answers 500.
struct StorageError : std::runtime_error {
    using std::runtime_error::runtime_error;
};

}  // namespace todo::infrastructure
