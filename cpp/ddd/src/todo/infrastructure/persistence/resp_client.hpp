#pragma once

#include <cstddef>
#include <cstdint>
#include <string>
#include <string_view>
#include <vector>

// Minimal Redis client: RESP2 over one blocking TCP socket. It covers what
// RedisTodoRepository needs and nothing more. A real service would use
// hiredis or redis-plus-plus here.

namespace todo::infrastructure {

struct RedisEndpoint {
    std::string host;
    std::uint16_t port = 6379;
    int db = 0;
};

// Parses redis://host[:port][/db]. Throws std::invalid_argument.
RedisEndpoint parse_redis_url(std::string_view url);

struct RespReply {
    enum class Kind { Status, Error, Integer, Bulk, Nil, Array };
    Kind kind = Kind::Nil;
    std::string text;                 // Status, Error, Bulk
    long long integer = 0;            // Integer
    std::vector<RespReply> elements;  // Array
};

// Not thread-safe; the owner serializes calls. Connects on first use and
// reconnects on the next call after an I/O error.
class RespClient {
public:
    explicit RespClient(RedisEndpoint endpoint);
    ~RespClient();
    RespClient(const RespClient&) = delete;
    RespClient& operator=(const RespClient&) = delete;

    // Sends one command and returns its reply. Throws StorageError on I/O
    // failure or an error reply.
    RespReply command(const std::vector<std::string>& args);

    // Writes every command at once, then reads one reply per command. Error
    // replies are returned, not thrown. Throws StorageError on I/O failure.
    std::vector<RespReply> pipeline(const std::vector<std::vector<std::string>>& commands);

private:
    void connect();
    void disconnect();
    void write_all(std::string_view data);
    void fill();
    std::string read_line();
    std::string read_exact(std::size_t n);
    RespReply read_reply();

    RedisEndpoint endpoint_;
    int fd_ = -1;
    std::string buf_;  // bytes received but not yet parsed, from pos_
    std::size_t pos_ = 0;
};

}  // namespace todo::infrastructure
