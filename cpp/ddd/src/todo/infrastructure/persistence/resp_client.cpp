#include "todo/infrastructure/persistence/resp_client.hpp"

#include <netdb.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include <cerrno>
#include <charconv>
#include <cstring>
#include <stdexcept>
#include <system_error>
#include <utility>

#include "todo/infrastructure/persistence/storage_error.hpp"

namespace todo::infrastructure {
namespace {

#ifdef MSG_NOSIGNAL
constexpr int kSendFlags = MSG_NOSIGNAL;  // Linux: no SIGPIPE on a closed socket
#else
constexpr int kSendFlags = 0;  // macOS uses the SO_NOSIGPIPE socket option instead
#endif

template <typename T>
bool parse_int(std::string_view s, T& out) {
    const auto [end, ec] = std::from_chars(s.data(), s.data() + s.size(), out);
    return ec == std::errc{} && end == s.data() + s.size();
}

// *<n>\r\n then $<len>\r\n<arg>\r\n per argument.
void encode(std::string& out, const std::vector<std::string>& args) {
    out += '*' + std::to_string(args.size()) + "\r\n";
    for (const std::string& arg : args) {
        out += '$' + std::to_string(arg.size()) + "\r\n";
        out += arg;
        out += "\r\n";
    }
}

}  // namespace

RedisEndpoint parse_redis_url(std::string_view url) {
    constexpr std::string_view scheme = "redis://";
    if (!url.starts_with(scheme)) throw std::invalid_argument("REDIS_URL must start with redis://");
    std::string_view rest = url.substr(scheme.size());
    if (rest.find('@') != std::string_view::npos) {
        throw std::invalid_argument("REDIS_URL credentials are not supported");
    }

    RedisEndpoint ep;
    if (const auto slash = rest.find('/'); slash != std::string_view::npos) {
        const std::string_view db = rest.substr(slash + 1);
        if (!db.empty() && (!parse_int(db, ep.db) || ep.db < 0)) {
            throw std::invalid_argument("REDIS_URL database must be a non-negative integer");
        }
        rest = rest.substr(0, slash);
    }
    if (const auto colon = rest.rfind(':'); colon != std::string_view::npos) {
        if (!parse_int(rest.substr(colon + 1), ep.port) || ep.port == 0) {
            throw std::invalid_argument("REDIS_URL port is invalid");
        }
        rest = rest.substr(0, colon);
    }
    if (rest.empty()) throw std::invalid_argument("REDIS_URL host is empty");
    ep.host = std::string(rest);
    return ep;
}

RespClient::RespClient(RedisEndpoint endpoint) : endpoint_(std::move(endpoint)) {}

RespClient::~RespClient() { disconnect(); }

void RespClient::disconnect() {
    if (fd_ >= 0) ::close(fd_);
    fd_ = -1;
    buf_.clear();
    pos_ = 0;
}

void RespClient::connect() {
    addrinfo hints{};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    addrinfo* found = nullptr;
    const std::string port = std::to_string(endpoint_.port);
    if (const int rc = ::getaddrinfo(endpoint_.host.c_str(), port.c_str(), &hints, &found); rc != 0) {
        throw StorageError("redis: cannot resolve " + endpoint_.host + ": " + ::gai_strerror(rc));
    }

    int last_errno = 0;
    for (const addrinfo* ai = found; ai != nullptr; ai = ai->ai_next) {
        const int fd = ::socket(ai->ai_family, ai->ai_socktype, ai->ai_protocol);
        if (fd < 0) {
            last_errno = errno;
            continue;
        }
        if (::connect(fd, ai->ai_addr, ai->ai_addrlen) == 0) {
            fd_ = fd;
            break;
        }
        last_errno = errno;
        ::close(fd);
    }
    ::freeaddrinfo(found);
    if (fd_ < 0) {
        throw StorageError("redis: cannot connect to " + endpoint_.host + ":" + port + ": " +
                           std::strerror(last_errno));
    }

    // A stalled server should fail the request, not hang the thread.
    timeval timeout{5, 0};
    ::setsockopt(fd_, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout);
    ::setsockopt(fd_, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof timeout);
#ifdef SO_NOSIGPIPE
    const int yes = 1;
    ::setsockopt(fd_, SOL_SOCKET, SO_NOSIGPIPE, &yes, sizeof yes);
#endif

    if (endpoint_.db != 0) {
        std::string out;
        encode(out, {"SELECT", std::to_string(endpoint_.db)});
        write_all(out);
        const RespReply reply = read_reply();
        if (reply.kind == RespReply::Kind::Error) throw StorageError("redis: " + reply.text);
    }
}

void RespClient::write_all(std::string_view data) {
    while (!data.empty()) {
        const ssize_t n = ::send(fd_, data.data(), data.size(), kSendFlags);
        if (n < 0) {
            if (errno == EINTR) continue;
            throw StorageError(std::string("redis: send failed: ") + std::strerror(errno));
        }
        data.remove_prefix(static_cast<std::size_t>(n));
    }
}

void RespClient::fill() {
    // Drop consumed bytes so the buffer does not grow across replies.
    buf_.erase(0, pos_);
    pos_ = 0;
    char chunk[4096];
    for (;;) {
        const ssize_t n = ::recv(fd_, chunk, sizeof chunk, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) throw StorageError(std::string("redis: recv failed: ") + std::strerror(errno));
        if (n == 0) throw StorageError("redis: connection closed");
        buf_.append(chunk, static_cast<std::size_t>(n));
        return;
    }
}

std::string RespClient::read_line() {
    std::size_t end;
    while ((end = buf_.find("\r\n", pos_)) == std::string::npos) fill();
    std::string line = buf_.substr(pos_, end - pos_);
    pos_ = end + 2;
    return line;
}

std::string RespClient::read_exact(std::size_t n) {
    while (buf_.size() - pos_ < n + 2) fill();  // payload plus trailing \r\n
    std::string out = buf_.substr(pos_, n);
    pos_ += n + 2;
    return out;
}

RespReply RespClient::read_reply() {
    const std::string line = read_line();
    if (line.empty()) throw StorageError("redis: empty reply line");
    const std::string_view body = std::string_view(line).substr(1);

    RespReply reply;
    switch (line[0]) {
        case '+':
            reply.kind = RespReply::Kind::Status;
            reply.text = body;
            return reply;
        case '-':
            reply.kind = RespReply::Kind::Error;
            reply.text = body;
            return reply;
        case ':':
            reply.kind = RespReply::Kind::Integer;
            if (!parse_int(body, reply.integer)) throw StorageError("redis: bad integer reply");
            return reply;
        case '$': {
            long long len = 0;
            if (!parse_int(body, len) || len < -1) throw StorageError("redis: bad bulk length");
            if (len == -1) return reply;  // Nil
            reply.kind = RespReply::Kind::Bulk;
            reply.text = read_exact(static_cast<std::size_t>(len));
            return reply;
        }
        case '*': {
            long long count = 0;
            if (!parse_int(body, count) || count < -1) throw StorageError("redis: bad array length");
            if (count == -1) return reply;  // Nil, e.g. EXEC after WATCH abort
            reply.kind = RespReply::Kind::Array;
            reply.elements.reserve(static_cast<std::size_t>(count));
            for (long long i = 0; i < count; ++i) reply.elements.push_back(read_reply());
            return reply;
        }
        default:
            throw StorageError("redis: unknown reply type");
    }
}

std::vector<RespReply> RespClient::pipeline(const std::vector<std::vector<std::string>>& commands) {
    try {
        if (fd_ < 0) connect();
        std::string out;
        for (const auto& args : commands) encode(out, args);
        write_all(out);
        std::vector<RespReply> replies;
        replies.reserve(commands.size());
        for (std::size_t i = 0; i < commands.size(); ++i) replies.push_back(read_reply());
        return replies;
    } catch (...) {
        // The stream position is unknown after a failure; start fresh next time.
        disconnect();
        throw;
    }
}

RespReply RespClient::command(const std::vector<std::string>& args) {
    RespReply reply = std::move(pipeline({args}).front());
    if (reply.kind == RespReply::Kind::Error) throw StorageError("redis: " + reply.text);
    return reply;
}

}  // namespace todo::infrastructure
