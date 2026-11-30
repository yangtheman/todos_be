#pragma once

#include <cstdint>
#include <functional>

#include "adapters/http_types.hpp"

// Minimal HTTP/1.1 server on POSIX sockets: one thread per connection,
// Content-Length bodies only, one request per connection (Connection: close).
// For learning; use cpp-httplib or Drogon in production.

using HttpHandler = std::function<HttpResponse(const HttpRequest&)>;

// Listens on 127.0.0.1:port and never returns. Throws std::system_error if
// the socket cannot be bound.
void serve(std::uint16_t port, const HttpHandler& handler);
