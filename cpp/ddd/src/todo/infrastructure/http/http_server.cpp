#include "todo/infrastructure/http/http_server.hpp"

#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include <cctype>
#include <cerrno>
#include <charconv>
#include <csignal>
#include <cstddef>
#include <iostream>
#include <string>
#include <string_view>
#include <system_error>
#include <thread>

namespace {

constexpr std::size_t kMaxHeaderBytes = 16 * 1024;
constexpr std::size_t kMaxBodyBytes = 1024 * 1024;

const char* reason(int status) {
    switch (status) {
        case 200: return "OK";
        case 201: return "Created";
        case 204: return "No Content";
        case 400: return "Bad Request";
        case 404: return "Not Found";
        case 405: return "Method Not Allowed";
        case 413: return "Content Too Large";
        default: return "Internal Server Error";
    }
}

bool send_all(int fd, std::string_view data) {
    while (!data.empty()) {
        const ssize_t n = ::send(fd, data.data(), data.size(), 0);
        if (n < 0) {
            if (errno == EINTR) continue;
            return false;
        }
        data.remove_prefix(static_cast<std::size_t>(n));
    }
    return true;
}

void write_response(int fd, const HttpResponse& res) {
    std::string out = "HTTP/1.1 " + std::to_string(res.status) + " " + reason(res.status) + "\r\n";
    if (res.status != 204) {
        out += "Content-Type: application/json\r\n";
        out += "Content-Length: " + std::to_string(res.body.size()) + "\r\n";
    }
    out += "Connection: close\r\n\r\n";
    if (res.status != 204) out += res.body;
    send_all(fd, out);
}

// Appends whatever recv returns. False on EOF, error, or timeout.
bool read_more(int fd, std::string& buf) {
    char chunk[4096];
    for (;;) {
        const ssize_t n = ::recv(fd, chunk, sizeof chunk, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return false;
        buf.append(chunk, static_cast<std::size_t>(n));
        return true;
    }
}

std::string lowercase(std::string_view s) {
    std::string out(s);
    for (char& c : out) c = static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    return out;
}

std::string_view trim(std::string_view s) {
    while (!s.empty() && (s.front() == ' ' || s.front() == '\t')) s.remove_prefix(1);
    while (!s.empty() && (s.back() == ' ' || s.back() == '\t')) s.remove_suffix(1);
    return s;
}

void bad_request(int fd, int status = 400) {
    write_response(fd, {status, R"({"error":"bad request"})"});
}

void handle_connection(int fd, const HttpHandler& handler) {
    std::string buf;
    std::size_t header_end;
    while ((header_end = buf.find("\r\n\r\n")) == std::string::npos) {
        if (buf.size() > kMaxHeaderBytes) return bad_request(fd);
        if (!read_more(fd, buf)) return;
    }

    // Request line: METHOD SP TARGET SP VERSION
    const std::string_view head(buf.data(), header_end);
    std::size_t line_end = head.find("\r\n");
    const std::string_view request_line = head.substr(0, line_end);
    const std::size_t sp1 = request_line.find(' ');
    const std::size_t sp2 = request_line.rfind(' ');
    if (sp1 == std::string_view::npos || sp1 == sp2) return bad_request(fd);

    HttpRequest req;
    req.method = std::string(request_line.substr(0, sp1));
    std::string_view target = request_line.substr(sp1 + 1, sp2 - sp1 - 1);
    target = target.substr(0, target.find('?'));
    req.path = std::string(target);

    // Headers: only Content-Length and Expect matter here.
    std::size_t content_length = 0;
    bool expect_continue = false;
    while (line_end != std::string_view::npos) {
        const std::size_t start = line_end + 2;
        line_end = head.find("\r\n", start);
        const std::string_view line = head.substr(start, line_end - start);
        const std::size_t colon = line.find(':');
        if (colon == std::string_view::npos) continue;
        const std::string name = lowercase(trim(line.substr(0, colon)));
        const std::string_view value = trim(line.substr(colon + 1));
        if (name == "content-length") {
            const auto [end, ec] =
                std::from_chars(value.data(), value.data() + value.size(), content_length);
            if (ec != std::errc{} || end != value.data() + value.size()) return bad_request(fd);
        } else if (name == "expect" && lowercase(value) == "100-continue") {
            expect_continue = true;
        }
    }
    if (content_length > kMaxBodyBytes) return bad_request(fd, 413);

    req.body = buf.substr(header_end + 4);
    // curl sends "Expect: 100-continue" for larger bodies and waits for this.
    if (expect_continue && req.body.size() < content_length) {
        send_all(fd, "HTTP/1.1 100 Continue\r\n\r\n");
    }
    while (req.body.size() < content_length) {
        if (!read_more(fd, req.body)) return;
    }
    req.body.resize(content_length);

    HttpResponse res;
    try {
        res = handler(req);
    } catch (const std::exception& e) {
        std::cerr << "unhandled error: " << e.what() << '\n';
        res = {500, R"({"error":"internal server error"})"};
    }
    write_response(fd, res);
}

}  // namespace

void serve(std::uint16_t port, const HttpHandler& handler) {
    // Writing to a socket the client already closed raises SIGPIPE, which
    // kills the process by default. Ignore it and let send() return an error.
    std::signal(SIGPIPE, SIG_IGN);

    const int listener = ::socket(AF_INET, SOCK_STREAM, 0);
    if (listener < 0) throw std::system_error(errno, std::generic_category(), "socket");

    const int yes = 1;
    ::setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof yes);

    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port = htons(port);
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (::bind(listener, reinterpret_cast<sockaddr*>(&addr), sizeof addr) < 0) {
        throw std::system_error(errno, std::generic_category(), "bind");
    }
    if (::listen(listener, 128) < 0) {
        throw std::system_error(errno, std::generic_category(), "listen");
    }
    std::cout << "listening on http://localhost:" << port << std::endl;

    for (;;) {
        const int fd = ::accept(listener, nullptr, nullptr);
        if (fd < 0) continue;  // EINTR, ECONNABORTED, fd exhaustion: try again

        // Drop clients that stall mid-request instead of holding a thread forever.
        timeval timeout{10, 0};
        ::setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout);

        // Detached: serve() never returns, so `handler` outlives every thread.
        std::thread([fd, &handler] {
            handle_connection(fd, handler);
            ::close(fd);
        }).detach();
    }
}
