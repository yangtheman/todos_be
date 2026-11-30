#pragma once

#include <cstdint>
#include <functional>
#include <string>

// Minimal HTTP/1.1 server on POSIX sockets: one thread per connection,
// Content-Length bodies only, one request per connection (Connection: close).
// For learning; use cpp-httplib or Drogon in production.

struct HttpRequest {
    std::string method;
    std::string path;  // without query string
    std::string body;
};

struct HttpResponse {
    int status = 200;
    std::string body;  // JSON; empty for 204
};

using HttpHandler = std::function<HttpResponse(const HttpRequest&)>;

// Listens on 127.0.0.1:port and never returns. Throws std::system_error if
// the socket cannot be bound.
void serve(std::uint16_t port, const HttpHandler& handler);
