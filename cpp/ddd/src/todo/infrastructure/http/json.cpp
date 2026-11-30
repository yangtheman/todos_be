#include "todo/infrastructure/http/json.hpp"

#include <cstdint>
#include <cstdlib>
#include <utility>

namespace json {
namespace {

class Parser {
public:
    explicit Parser(std::string_view text) : s_(text) {}

    Object parse_object() {
        skip_ws();
        expect('{');
        Object obj;
        skip_ws();
        if (peek() == '}') {
            ++pos_;
        } else {
            for (;;) {
                skip_ws();
                if (peek() != '"') fail("expected string key");
                std::string key = parse_string();
                skip_ws();
                expect(':');
                skip_ws();
                obj.insert_or_assign(std::move(key), parse_value());
                skip_ws();
                const char c = next();
                if (c == '}') break;
                if (c != ',') fail("expected ',' or '}'");
            }
        }
        skip_ws();
        if (pos_ != s_.size()) fail("unexpected trailing characters");
        return obj;
    }

private:
    std::string_view s_;
    std::size_t pos_ = 0;

    [[noreturn]] void fail(const std::string& msg) const {
        throw ParseError(msg + " at offset " + std::to_string(pos_));
    }

    char peek() const { return pos_ < s_.size() ? s_[pos_] : '\0'; }

    char next() {
        if (pos_ >= s_.size()) fail("unexpected end of input");
        return s_[pos_++];
    }

    void expect(char c) {
        if (peek() != c) fail(std::string("expected '") + c + "'");
        ++pos_;
    }

    bool consume(std::string_view word) {
        if (s_.substr(pos_, word.size()) != word) return false;
        pos_ += word.size();
        return true;
    }

    void skip_ws() {
        while (pos_ < s_.size() &&
               (s_[pos_] == ' ' || s_[pos_] == '\t' || s_[pos_] == '\n' || s_[pos_] == '\r')) {
            ++pos_;
        }
    }

    Value parse_value() {
        const char c = peek();
        if (c == '"') return parse_string();
        if (consume("true")) return true;
        if (consume("false")) return false;
        if (consume("null")) return nullptr;
        if (c == '-' || (c >= '0' && c <= '9')) return parse_number();
        if (c == '{' || c == '[') fail("nested objects and arrays are not supported");
        fail("unexpected character");
    }

    static bool is_digit(char c) { return c >= '0' && c <= '9'; }

    // Validates the JSON number grammar, then converts with strtod.
    double parse_number() {
        const std::size_t start = pos_;
        if (peek() == '-') ++pos_;
        if (peek() == '0') {
            ++pos_;
        } else if (is_digit(peek())) {
            while (is_digit(peek())) ++pos_;
        } else {
            fail("invalid number");
        }
        if (peek() == '.') {
            ++pos_;
            if (!is_digit(peek())) fail("invalid number");
            while (is_digit(peek())) ++pos_;
        }
        if (peek() == 'e' || peek() == 'E') {
            ++pos_;
            if (peek() == '+' || peek() == '-') ++pos_;
            if (!is_digit(peek())) fail("invalid number");
            while (is_digit(peek())) ++pos_;
        }
        const std::string digits(s_.substr(start, pos_ - start));
        return std::strtod(digits.c_str(), nullptr);
    }

    std::uint32_t parse_hex4() {
        std::uint32_t v = 0;
        for (int i = 0; i < 4; ++i) {
            const char c = next();
            v <<= 4;
            if (c >= '0' && c <= '9') v |= static_cast<std::uint32_t>(c - '0');
            else if (c >= 'a' && c <= 'f') v |= static_cast<std::uint32_t>(c - 'a' + 10);
            else if (c >= 'A' && c <= 'F') v |= static_cast<std::uint32_t>(c - 'A' + 10);
            else fail("invalid \\u escape");
        }
        return v;
    }

    // Reads the hex digits after "\u". Combines a UTF-16 surrogate pair into
    // one code point.
    std::uint32_t parse_unicode_escape() {
        const std::uint32_t cp = parse_hex4();
        if (cp >= 0xD800 && cp <= 0xDBFF) {
            if (!consume("\\u")) fail("unpaired surrogate");
            const std::uint32_t lo = parse_hex4();
            if (lo < 0xDC00 || lo > 0xDFFF) fail("invalid low surrogate");
            return 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
        }
        if (cp >= 0xDC00 && cp <= 0xDFFF) fail("unpaired surrogate");
        return cp;
    }

    static void append_utf8(std::string& out, std::uint32_t cp) {
        if (cp < 0x80) {
            out += static_cast<char>(cp);
        } else if (cp < 0x800) {
            out += static_cast<char>(0xC0 | (cp >> 6));
            out += static_cast<char>(0x80 | (cp & 0x3F));
        } else if (cp < 0x10000) {
            out += static_cast<char>(0xE0 | (cp >> 12));
            out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
            out += static_cast<char>(0x80 | (cp & 0x3F));
        } else {
            out += static_cast<char>(0xF0 | (cp >> 18));
            out += static_cast<char>(0x80 | ((cp >> 12) & 0x3F));
            out += static_cast<char>(0x80 | ((cp >> 6) & 0x3F));
            out += static_cast<char>(0x80 | (cp & 0x3F));
        }
    }

    std::string parse_string() {
        expect('"');
        std::string out;
        for (;;) {
            const char c = next();
            if (c == '"') return out;
            if (static_cast<unsigned char>(c) < 0x20) fail("control character in string");
            if (c != '\\') {
                out += c;
                continue;
            }
            switch (next()) {
                case '"': out += '"'; break;
                case '\\': out += '\\'; break;
                case '/': out += '/'; break;
                case 'b': out += '\b'; break;
                case 'f': out += '\f'; break;
                case 'n': out += '\n'; break;
                case 'r': out += '\r'; break;
                case 't': out += '\t'; break;
                case 'u': append_utf8(out, parse_unicode_escape()); break;
                default: fail("invalid escape");
            }
        }
    }
};

const char* type_name(const Value& v) {
    switch (v.index()) {
        case 0: return "null";
        case 1: return "boolean";
        case 2: return "number";
        default: return "string";
    }
}

template <typename T>
std::optional<T> get_as(const Object& obj, std::string_view key, const char* expected) {
    const auto it = obj.find(key);
    if (it == obj.end()) return std::nullopt;
    if (const T* v = std::get_if<T>(&it->second)) return *v;
    throw TypeError(std::string(key) + " must be a " + expected + ", got " + type_name(it->second));
}

}  // namespace

Object parse_object(std::string_view text) { return Parser(text).parse_object(); }

std::string quote(std::string_view text) {
    static constexpr char hex[] = "0123456789abcdef";
    std::string out = "\"";
    for (const char c : text) {
        switch (c) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\b': out += "\\b"; break;
            case '\f': out += "\\f"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (static_cast<unsigned char>(c) < 0x20) {
                    out += "\\u00";
                    out += hex[(c >> 4) & 0xF];
                    out += hex[c & 0xF];
                } else {
                    out += c;  // UTF-8 bytes pass through unchanged
                }
        }
    }
    out += '"';
    return out;
}

std::optional<std::string> get_string(const Object& obj, std::string_view key) {
    return get_as<std::string>(obj, key, "string");
}

std::optional<bool> get_bool(const Object& obj, std::string_view key) {
    return get_as<bool>(obj, key, "boolean");
}

}  // namespace json
