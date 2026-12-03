// Bridge between the C++ host driver and the Stage-1 self-hosted K modules
// compiled from `src/k/*.k` into `k_selfhost`.
#pragma once

#include <atomic>
#include <cstdint>
#include <string>
#include <string_view>

#include "k_selfhost.h"

namespace klang::selfhost {

// Scoped runtime session for calling into `k_selfhost` on any OS thread.
// Nested sessions on the same thread reuse the active `k_init()` state;
// leaving the outermost session calls `k_exit()` so data-stack regions and
// fault handlers are released before any hosted TinyCC JIT execution.
struct Session {
    Session();
    ~Session();
    Session(const Session &) = delete;
    Session &operator=(const Session &) = delete;
};

inline sl_u8 Slice(std::string_view sv) {
    return sl_u8 { reinterpret_cast<uint8_t *>(const_cast<char *>(sv.data())),
                   static_cast<int64_t>(sv.size()) };
}

inline sl_i64 SliceI64(const int64_t *data, size_t len) {
    return sl_i64 { const_cast<int64_t *>(data), static_cast<int64_t>(len) };
}

void SetStackFloor(uintptr_t floor);

inline void PackStr(std::string &buf, std::string_view sv) {
    buf.append(sv.data(), sv.size());
    buf.push_back('\0');
}

inline void PackI64(std::string &buf, int64_t v) {
    auto s = std::to_string(v);
    buf.append(s);
    buf.push_back('\0');
}

inline void PackBytes(std::string &buf, std::string_view bytes) {
    PackI64(buf, static_cast<int64_t>(bytes.size()));
    buf.append(bytes);
}

inline void PackU64(std::string &buf, uint64_t v) {
    auto s = std::to_string(v);
    buf.append(s);
    buf.push_back('\0');
}

template<typename Fn>
inline void ForEachNulStr(std::string_view buf, Fn &&fn) {
    size_t pos = 0;
    while (pos < buf.size()) {
        auto nul = buf.find('\0', pos);
        if (nul == std::string_view::npos) break;
        fn(buf.substr(pos, nul - pos));
        pos = nul + 1;
    }
}

std::string &HostOut();
uint64_t &HostU64();

}  // namespace klang::selfhost
