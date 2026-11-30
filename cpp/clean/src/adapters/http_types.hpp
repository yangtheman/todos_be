#pragma once

#include <string>

// Request/response shapes the controller works with. Defined in the adapter
// layer so the controller does not depend on the socket server; the server
// (outer layer) depends on these instead.

struct HttpRequest {
    std::string method;
    std::string path;  // without query string
    std::string body;
};

struct HttpResponse {
    int status = 200;
    std::string body;  // JSON; empty for 204
};
