// Host runtime session and C ABI output sinks for Stage-1 self-hosted K code.
#include "includes.h"
#include "utils.h"
#include "subproc.h"
#include "progress.h"
#include "k_host.h"
#include "selfhost_bridge.h"
#include "shaderc.h"
#include <filesystem>

namespace klang::selfhost {

namespace {
std::mutex g_selfhost_mutex;
thread_local int t_selfhost_depth = 0;
thread_local std::string t_host_out;
thread_local uint64_t t_host_u64 = 0;
thread_local std::string t_shader_buf;
thread_local std::string t_host_err;
thread_local uintptr_t t_stack_floor = 0;
std::mutex g_shader_cache_mutex;
std::map<std::tuple<int, std::string, std::string>, std::string> g_shader_cache;
std::mutex g_host_locks_mutex;
int64_t g_host_lock_next = 1;
std::map<int64_t, std::unique_ptr<klang::FileLock>> g_host_locks;
thread_local std::vector<std::unique_ptr<klang::ProgressStep>> t_progress_steps;

std::error_code HostRenamePath(const std::string &from, const std::string &to) {
    std::error_code ec;
#ifdef _WIN32
    for (int wait = 1;; wait *= 2) {
        std::filesystem::rename(std::filesystem::path(from), std::filesystem::path(to), ec);
        auto held = ec.category() == std::system_category() &&
                    (ec.value() == 5 || ec.value() == 32);
        if (held && wait <= 1024) {
            std::this_thread::sleep_for(std::chrono::milliseconds(wait));
            continue;
        }
        return ec;
    }
#else
    std::filesystem::rename(std::filesystem::path(from), std::filesystem::path(to), ec);
    return ec;
#endif
}

std::string_view ToSv(sl_u8 s) {
    return std::string_view(reinterpret_cast<const char *>(s.data), static_cast<size_t>(s.len));
}
}  // namespace

void SetStackFloor(uintptr_t floor) {
    t_stack_floor = floor;
}

Session::Session() {
    if (t_selfhost_depth == 0) {
        g_selfhost_mutex.lock();
        k_init(0, nullptr);
    }
    t_selfhost_depth++;
}

Session::~Session() {
    t_selfhost_depth--;
    if (t_selfhost_depth == 0) {
        k_exit();
        g_selfhost_mutex.unlock();
    }
}

std::string &HostOut() { return t_host_out; }
uint64_t &HostU64() { return t_host_u64; }

}  // namespace klang::selfhost

extern "C" {

void klang_sh_host_set(sl_u8 data) {
    klang::selfhost::HostOut().assign(reinterpret_cast<const char *>(data.data),
                                      static_cast<size_t>(data.len));
}

void klang_sh_host_set_u64(k_u64 val) {
    klang::selfhost::HostU64() = static_cast<uint64_t>(val);
}

k_i64 klang_sh_compile_shader(sl_u8 source, sl_u8 path, k_i64 stage) {
    std::string src_s(reinterpret_cast<const char *>(source.data), static_cast<size_t>(source.len));
    std::string path_s(reinterpret_cast<const char *>(path.data), static_cast<size_t>(path.len));
    int st = static_cast<int>(stage);
    auto key = std::make_tuple(st, path_s, src_s);
    {
        std::lock_guard<std::mutex> lk(klang::selfhost::g_shader_cache_mutex);
        if (auto it = klang::selfhost::g_shader_cache.find(key);
            it != klang::selfhost::g_shader_cache.end()) {
            klang::selfhost::t_shader_buf = it->second;
            return 1;
        }
    }
    auto r = k_shaderc_compile(src_s.c_str(), path_s.c_str(), st);
    if (!r.blob) {
        klang::selfhost::t_shader_buf = r.error ? r.error : "shader compilation failed";
        k_shaderc_free(&r);
        return 0;
    }
    std::string blob(reinterpret_cast<const char *>(r.blob), r.size);
    k_shaderc_free(&r);
    klang::selfhost::t_shader_buf = blob;
    {
        std::lock_guard<std::mutex> lk(klang::selfhost::g_shader_cache_mutex);
        klang::selfhost::g_shader_cache.emplace(std::move(key), std::move(blob));
    }
    return 1;
}

k_i64 klang_sh_shader_len(void) {
    return static_cast<k_i64>(klang::selfhost::t_shader_buf.size());
}

void klang_sh_shader_copy(sl_u8 dst) {
    auto n = klang::selfhost::t_shader_buf.size();
    if (n > 0 && static_cast<size_t>(dst.len) >= n)
        std::memcpy(dst.data, klang::selfhost::t_shader_buf.data(), n);
}

k_i64 klang_sh_k_rounds(void) {
    return std::getenv("K_ROUNDS") ? 1 : 0;
}

void klang_sh_stderr(sl_u8 s) {
    if (s.len > 0) std::fwrite(s.data, 1, static_cast<size_t>(s.len), stderr);
}

k_i64 klang_sh_stack_low(void) {
    if (k_host_lsp_cancel_triggered()) return 2;
    if (klang::selfhost::t_stack_floor == 0) return 0;
#ifdef _MSC_VER
    uintptr_t sp = reinterpret_cast<uintptr_t>(_AddressOfReturnAddress());
#else
    uintptr_t sp = reinterpret_cast<uintptr_t>(__builtin_frame_address(0));
#endif
    return sp < klang::selfhost::t_stack_floor ? 1 : 0;
}

k_i64 klang_sh_host_lock_acquire(sl_u8 path, sl_u8 waiting, k_i64 mode) {
    klang::selfhost::t_host_err.clear();
    auto m = mode == 1 ? klang::FileLock::Mode::Shared
           : mode == 2 ? klang::FileLock::Mode::TryExclusive
                       : klang::FileLock::Mode::Exclusive;
    try {
        auto lk = std::make_unique<klang::FileLock>(
            std::string(klang::selfhost::ToSv(path)),
            std::string(klang::selfhost::ToSv(waiting)), m);
        if (!*lk) return 0;
        std::lock_guard<std::mutex> guard(klang::selfhost::g_host_locks_mutex);
        int64_t id = klang::selfhost::g_host_lock_next++;
        klang::selfhost::g_host_locks.emplace(id, std::move(lk));
        return static_cast<k_i64>(id);
    } catch (const klang::CompileError &e) {
        klang::selfhost::t_host_err = e.msg;
        return -1;
    }
}

void klang_sh_host_lock_release(k_i64 handle) {
    if (handle <= 0) return;
    std::unique_ptr<klang::FileLock> lk;
    {
        std::lock_guard<std::mutex> guard(klang::selfhost::g_host_locks_mutex);
        auto it = klang::selfhost::g_host_locks.find(static_cast<int64_t>(handle));
        if (it != klang::selfhost::g_host_locks.end()) {
            lk = std::move(it->second);
            klang::selfhost::g_host_locks.erase(it);
        }
    }
}

k_i64 klang_sh_host_exchange_dirs(sl_u8 a, sl_u8 b) {
    klang::selfhost::t_host_err.clear();
    std::error_code ec;
    if (klang::ExchangeDirectories(std::string(klang::selfhost::ToSv(a)),
                                   std::string(klang::selfhost::ToSv(b)), ec)) {
        return 1;
    }
    if (!ec) return 0;
    klang::selfhost::t_host_err = ec.message();
    return -1;
}

k_i64 klang_sh_host_rename(sl_u8 a, sl_u8 b) {
    klang::selfhost::t_host_err.clear();
    auto ec = klang::selfhost::HostRenamePath(std::string(klang::selfhost::ToSv(a)),
                                              std::string(klang::selfhost::ToSv(b)));
    if (!ec) return 1;
    klang::selfhost::t_host_err = ec.message();
    return 0;
}

k_i64 klang_sh_host_err_len(void) {
    return static_cast<k_i64>(klang::selfhost::t_host_err.size());
}

void klang_sh_host_err_copy(sl_u8 dst) {
    auto n = klang::selfhost::t_host_err.size();
    if (n > 0 && static_cast<size_t>(dst.len) >= n)
        std::memcpy(dst.data, klang::selfhost::t_host_err.data(), n);
}

void klang_sh_host_progress_step_begin(sl_u8 label, k_i64 announce) {
    klang::selfhost::t_progress_steps.push_back(
        std::make_unique<klang::ProgressStep>(
            std::string(klang::selfhost::ToSv(label)), announce != 0));
}

void klang_sh_host_progress_step_end(void) {
    if (!klang::selfhost::t_progress_steps.empty())
        klang::selfhost::t_progress_steps.pop_back();
}

void klang_sh_host_progress_print(sl_u8 text) {
    klang::ProgressPrint(std::string(klang::selfhost::ToSv(text)));
}

k_i64 klang_sh_host_progress_live(void) {
    return klang::ProgressLive() ? 1 : 0;
}

void klang_sh_host_progress_plain(void) {
    klang::ProgressPlain();
}

void klang_sh_host_progress_output(sl_u8 data) {
    if (data.len > 0)
        klang::ProgressOutput(reinterpret_cast<const char *>(data.data), static_cast<size_t>(data.len));
}

void klang_sh_host_lock_keep(k_i64 handle) {
    if (handle <= 0) return;
    std::lock_guard<std::mutex> guard(klang::selfhost::g_host_locks_mutex);
    auto it = klang::selfhost::g_host_locks.find(static_cast<int64_t>(handle));
    if (it != klang::selfhost::g_host_locks.end()) {
        it->second->KeepUntilProcessExit();
        klang::selfhost::g_host_locks.erase(it);
    }
}

}  // extern "C"
