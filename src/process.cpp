// K compiler — other processes (subproc.h), over subprocess.h. This is
// kept apart so the platform headers it needs stay out of the compiler.

#include "includes.h"
#include "utils.h"
#include "subproc.h"
#include "progress.h"
#include <condition_variable>

#ifdef _MSC_VER
    #pragma warning(push, 0)
#endif
#include "subprocess.h"
#ifdef _MSC_VER
    #pragma warning(pop)
#endif

#ifdef _WIN32
    #define WIN32_LEAN_AND_MEAN
    #define NOMINMAX
    #include <windows.h>
    #include <io.h>
#else
    #include <unistd.h>
    #include <dlfcn.h>
    #include <fcntl.h>
    #include <sys/file.h>
    #include <sys/stat.h>
    #ifdef __linux__
        #include <linux/fs.h>
        #include <sys/syscall.h>
    #endif
#endif

namespace klang {

bool ExchangeDirectories(const string &first, const string &second, std::error_code &ec) {
    ec.clear();
    #if defined(__linux__) && defined(SYS_renameat2)
        auto result = syscall(SYS_renameat2, AT_FDCWD, first.c_str(), AT_FDCWD, second.c_str(), RENAME_EXCHANGE);
    #elif defined(__APPLE__) && defined(RENAME_SWAP)
        auto result = renamex_np(first.c_str(), second.c_str(), RENAME_SWAP);
    #else
        (void)first; (void)second;
        return false;
    #endif
    #if (defined(__linux__) && defined(SYS_renameat2)) || (defined(__APPLE__) && defined(RENAME_SWAP))
        if (result == 0) return true;
        if (errno != ENOSYS && errno != EOPNOTSUPP && errno != EINVAL)
            ec = std::error_code(errno, std::generic_category());
        return false;
    #endif
}

#ifdef _WIN32
static void SuppressWin32ErrorDialogs() {
    static once_flag once;
    call_once(once, [] {
        SetErrorMode(SEM_FAILCRITICALERRORS | SEM_NOGPFAULTERRORBOX | SEM_NOOPENFILEERRORBOX);
    });
}
#endif

ProcessResult RunProcess(const vector<string> &argv, const string &cwd, bool echo,
                         string *captured_stderr, int timeout_ms, size_t capture_limit) {
    #ifdef _WIN32
        SuppressWin32ErrorDialogs();
    #endif
    ProcessResult r;
    vector<const char *> args;
    for (auto &a : argv) args.push_back(a.c_str());
    args.push_back(nullptr);
    // Combine streams by default to preserve their order. When the caller
    // needs stdout separately, drain both pipes while the child is alive.
    auto options = subprocess_option_inherit_environment |
                   subprocess_option_search_user_path | subprocess_option_enable_async |
                   subprocess_option_no_window;
    if (timeout_ms > 0) options |= subprocess_option_process_group;
    if (captured_stderr) captured_stderr->clear();
    else options |= subprocess_option_combined_stdout_stderr;
    subprocess_s p;
    if (subprocess_create_ex(args.data(), options, nullptr, cwd.empty() ? nullptr : cwd.c_str(),
                             &p)) {
        // subprocess.h leaves the reason in GetLastError on Windows, in
        // errno elsewhere.
        auto what = cat("cannot start ", argv.empty() ? string("(nothing)") : argv[0]);
        #ifdef _WIN32
            r.output = cat(what, " (Windows error ", (unsigned)GetLastError(), ")");
        #else
            r.output = cat(what, ": ", strerror(errno));
        #endif
        return r;
    }
    r.started = true;
    // No input is sent. Give the child EOF before reading its output, since
    // it may wait for input before it prints anything or exits.
    fclose(p.stdin_file);
    p.stdin_file = nullptr;
    mutex wd_mu;
    condition_variable wd_cv;
    bool wd_done = false;
    bool timed_out = false;
    thread watchdog;
    if (timeout_ms > 0) watchdog = thread([&] {
        unique_lock<mutex> lk(wd_mu);
        if (!wd_cv.wait_for(lk, chrono::milliseconds(timeout_ms), [&] { return wd_done; })) {
            timed_out = true;
            subprocess_terminate(&p);
        }
    });
    struct WatchdogJoin {
        mutex &m; condition_variable &cv; bool &done; thread &t;
        void Stop() {
            if (!t.joinable()) return;
            { lock_guard<mutex> lk(m); done = true; }
            cv.notify_all();
            t.join();
        }
        ~WatchdogJoin() { Stop(); }
    } wd_guard { wd_mu, wd_cv, wd_done, watchdog };
    thread drain;
    struct DrainJoin {
        thread &t;
        ~DrainJoin() { if (t.joinable()) t.join(); }
    } drain_guard { drain };
    auto append_output = [capture_limit](string &out, const char *buf, size_t n) {
        auto kept = min(n, capture_limit - out.size());
        out.append(buf, kept);
        return kept != n;
    };
    bool stderr_truncated = false;
    if (captured_stderr) drain = thread([&] {
        char buf[4096];
        while (auto n = subprocess_read_stderr(&p, buf, sizeof buf))
            stderr_truncated |= append_output(*captured_stderr, buf, n);
    });
    char buf[4096];
    for (;;) {
        auto n = subprocess_read_stdout(&p, buf, sizeof buf);
        if (!n) break;
        r.output_truncated |= append_output(r.output, buf, n);
        if (echo) fwrite(buf, 1, n, stderr);
        ProgressOutput(buf, n);
    }
    if (drain.joinable()) drain.join();
    int code = -1;
    if (subprocess_join(&p, &code)) code = -1;
    wd_guard.Stop();
    subprocess_destroy(&p);
    r.code = timed_out ? -1 : code;
    r.timed_out = timed_out;
    r.output_truncated |= stderr_truncated;
    return r;
}

static bool IsFile(const string &path) {
    #ifdef _WIN32
        auto attr = GetFileAttributesA(path.c_str());
        return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
    #else
        // A directory one may search is X_OK too.
        struct stat st;
        return stat(path.c_str(), &st) == 0 && S_ISREG(st.st_mode) &&
               access(path.c_str(), X_OK) == 0;
    #endif
}

string FindOnPath(const string &name, const char *path) {
    if (name.find_first_of("/\\") != string::npos) return IsFile(name) ? name : "";
    vector<string> exts = { "" };
    #ifdef _WIN32
        constexpr char sep = ';';
        if (name.find('.') == string::npos) {
            auto pathext = getenv("PATHEXT");
            string list = pathext ? pathext : ".COM;.EXE;.BAT;.CMD";
            for (size_t i = 0; i < list.size();) {
                auto end = list.find(';', i);
                if (end == string::npos) end = list.size();
                auto ext = list.substr(i, end - i);
                for (auto &c : ext) c = (char)tolower((unsigned char)c);
                if (!ext.empty()) exts.push_back(ext);
                i = end + 1;
            }
        }
    #else
        constexpr char sep = ':';
    #endif
    if (!path) path = getenv("PATH");
    if (!path) return "";
    string dirs = path;
    for (size_t i = 0; i <= dirs.size();) {
        auto end = dirs.find(sep, i);
        if (end == string::npos) end = dirs.size();
        auto dir = dirs.substr(i, end - i);
        i = end + 1;
        if (dir.empty()) continue;
        for (auto &ext : exts) {
            #ifdef _WIN32
                const char *slash = "\\";
            #else
                const char *slash = "/";
            #endif
            auto cand = cat(dir, dir.back() == '/' || dir.back() == '\\' ? "" : slash, name, ext);
            if (IsFile(cand)) return cand;
        }
    }
    return "";
}

void SetEnvVar(const string &name, const string &value) {
    #ifdef _WIN32
        // Both the C runtime's copy, which getenv reads, and the process's
        // own block, which a started process inherits.
        _putenv_s(name.c_str(), value.c_str());
        SetEnvironmentVariableA(name.c_str(), value.c_str());
    #else
        setenv(name.c_str(), value.c_str(), 1);
    #endif
}

FileLock::FileLock(const string &path, const string &waiting, Mode mode) {
    optional<ProgressStep> step;
    if (!waiting.empty()) step.emplace(waiting);
    #ifdef _WIN32
        auto h = CreateFileA(path.c_str(), GENERIC_READ | GENERIC_WRITE,
                             FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS,
                             FILE_ATTRIBUTE_NORMAL, nullptr);
        auto error = h == INVALID_HANDLE_VALUE ? GetLastError() : ERROR_SUCCESS;
        if (h != INVALID_HANDLE_VALUE) {
            OVERLAPPED offset = {};
            DWORD flags = mode == Mode::Shared ? 0 : LOCKFILE_EXCLUSIVE_LOCK;
            if (mode == Mode::TryExclusive) flags |= LOCKFILE_FAIL_IMMEDIATELY;
            if (LockFileEx(h, flags, 0, 1, 0, &offset)) {
                handle = reinterpret_cast<intptr_t>(h);
                return;
            }
            error = GetLastError();
            CloseHandle(h);
            if (mode == Mode::TryExclusive && error == ERROR_LOCK_VIOLATION) return;
        }
        throw CompileError { cat("cannot lock ", path, " (Windows error ", (unsigned)error, ")") };
    #else
        auto fd = open(path.c_str(), O_CREAT | O_RDWR | O_CLOEXEC, 0666);
        if (fd >= 0) {
            int flags = mode == Mode::Shared ? LOCK_SH : LOCK_EX;
            if (mode == Mode::TryExclusive) flags |= LOCK_NB;
            int result;
            do { result = flock(fd, flags); } while (result < 0 && errno == EINTR);
            if (result == 0) {
                handle = fd;
                return;
            }
            auto error = errno;
            close(fd);
            if (mode == Mode::TryExclusive && (error == EAGAIN || error == EWOULDBLOCK)) return;
            errno = error;
        }
        throw CompileError { cat("cannot lock ", path, ": ", strerror(errno)) };
    #endif
}

FileLock::~FileLock() {
    if (handle == -1) return;
    #ifdef _WIN32
        CloseHandle(reinterpret_cast<HANDLE>(handle));
    #else
        close((int)handle);
    #endif
}

string MacSdkPath() {
    string sdk;
    #ifdef __APPLE__
        // As TinyCC finds the SDK's libraries (tccmacho.c's
        // tcc_add_macos_sdkpath): the SDK xcode-select made active, which
        // libxcselect knows without running xcrun.
        if (auto xcs = dlopen("libxcselect.dylib", RTLD_GLOBAL | RTLD_LAZY)) {
            auto f = (int (*)(unsigned, char **))dlsym(xcs, "xcselect_host_sdk_path");
            char *path = nullptr;
            if (f) f(1, &path);
            if (path) {
                sdk = path;
                free(path);
            }
        }
    #endif
    return sdk;
}

string BuildPathIdentity(const string &path, bool include_ctime) {
    #ifdef _WIN32
        auto h = CreateFileA(path.c_str(), FILE_READ_ATTRIBUTES,
                             FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                             nullptr, OPEN_EXISTING, FILE_FLAG_BACKUP_SEMANTICS, nullptr);
        if (h == INVALID_HANDLE_VALUE) {
            auto error = GetLastError();
            return error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND ? "missing" : "";
        }
        BY_HANDLE_FILE_INFORMATION info = {};
        auto got_info = GetFileInformationByHandle(h, &info);
        CloseHandle(h);
        if (!got_info) return {};
        auto id = cat(info.dwVolumeSerialNumber, ":", info.nFileIndexHigh, ":", info.nFileIndexLow,
                      ":", info.dwFileAttributes, ":", info.nFileSizeHigh, ":", info.nFileSizeLow,
                      ":", info.ftLastWriteTime.dwHighDateTime, ":", info.ftLastWriteTime.dwLowDateTime);
        if (include_ctime)
            Append(id, ":", info.ftCreationTime.dwHighDateTime, ":", info.ftCreationTime.dwLowDateTime);
        return id;
    #else
        struct stat st;
        if (stat(path.c_str(), &st) != 0) return errno == ENOENT ? "missing" : string();
        #ifdef __APPLE__
            const auto &modified = st.st_mtimespec;
            const auto &changed = st.st_ctimespec;
        #else
            const auto &modified = st.st_mtim;
            const auto &changed = st.st_ctim;
        #endif
        auto id = cat(st.st_dev, ":", st.st_ino, ":", st.st_mode, ":", st.st_size, ":",
                      modified.tv_sec, ":", modified.tv_nsec);
        if (include_ctime) Append(id, ":", changed.tv_sec, ":", changed.tv_nsec);
        return id;
    #endif
}

string MakeBuildTempDir(string path) {
    #ifdef _WIN32
        static atomic<uint64_t> seq { 0 };
        auto pos = path.rfind("XXXXXX");
        if (pos == string::npos) return {};
        auto pid = (uint64_t)GetCurrentProcessId();
        for (int attempt = 0; attempt < 128; ++attempt) {
            uint64_t v = (pid << 20) ^ (++seq) ^ (uint64_t)GetTickCount64();
            char tag[7];
            static const char hex[] = "0123456789abcdef";
            for (int i = 0; i < 6; ++i) tag[i] = hex[(v >> (i * 4)) & 0xF];
            tag[6] = 0;
            string cand = path;
            cand.replace(pos, 6, tag, 6);
            if (CreateDirectoryA(cand.c_str(), nullptr)) return cand;
            if (GetLastError() != ERROR_ALREADY_EXISTS) return {};
        }
        return {};
    #else
        if (mkdtemp(path.data())) return path;
        return {};
    #endif
}

string CommandLineText(const vector<string> &argv) {
    string s;
    for (auto &a : argv) {
        if (!s.empty()) s += ' ';
        if (!a.empty() && a.find_first_of(" \t\"'&|<>^();$`\\*?[") == string::npos) {
            s += a;
            continue;
        }
        // Backslashes stand, as Windows paths are full of them and only a
        // quote needs the escape on either platform's reading.
        s += '"';
        for (auto c : a) {
            if (c == '"') s += '\\';
            s += c;
        }
        s += '"';
    }
    return s;
}

struct PipeProcess::Impl {
    subprocess_s proc {};
    bool started = false;
    bool joined = false;
    mutex write_mu;
    mutex err_mu;
    string err_text;
    thread stderr_thread;
    string rbuf;
    size_t rpos = 0;

    bool Refill() {
        if (rpos > 0 && rpos >= rbuf.size()) {
            rbuf.clear();
            rpos = 0;
        } else if (rpos > 8192) {
            rbuf.erase(0, rpos);
            rpos = 0;
        }
        char tmp[4096];
        auto n = subprocess_read_stdout(&proc, tmp, sizeof tmp);
        if (!n) return false;
        rbuf.append(tmp, n);
        return true;
    }

    bool ReadLine(string &line) {
        line.clear();
        for (;;) {
            auto nl = rbuf.find('\n', rpos);
            if (nl != string::npos) {
                line.assign(rbuf.data() + rpos, nl - rpos);
                rpos = nl + 1;
                if (!line.empty() && line.back() == '\r') line.pop_back();
                return true;
            }
            if (!Refill()) return false;
        }
    }

    bool ReadExact(size_t n, string &out) {
        out.clear();
        out.reserve(n);
        while (out.size() < n) {
            auto avail = rbuf.size() - rpos;
            if (avail > 0) {
                auto take = min(avail, n - out.size());
                out.append(rbuf.data() + rpos, take);
                rpos += take;
            } else if (!Refill()) {
                return false;
            }
        }
        return true;
    }
};

PipeProcess::PipeProcess() : impl(make_unique<Impl>()) {}

PipeProcess::~PipeProcess() {
    if (impl && impl->started && !impl->joined) {
        CloseStdin();
        Terminate();
        Wait();
    }
}

bool PipeProcess::Start(const vector<string> &argv, const string &cwd, string &err) {
    #ifdef _WIN32
        SuppressWin32ErrorDialogs();
    #endif
    if (argv.empty()) {
        err = "empty command";
        return false;
    }
    vector<const char *> args;
    args.reserve(argv.size() + 1);
    for (auto &a : argv) args.push_back(a.c_str());
    args.push_back(nullptr);
    auto options = subprocess_option_inherit_environment |
                   subprocess_option_search_user_path |
                   subprocess_option_enable_async |
                   subprocess_option_no_window;
    if (subprocess_create_ex(args.data(), options, nullptr,
                             cwd.empty() ? nullptr : cwd.c_str(), &impl->proc)) {
        auto what = cat("cannot start ", argv[0]);
        #ifdef _WIN32
            err = cat(what, " (Windows error ", (unsigned)GetLastError(), ")");
        #else
            err = cat(what, ": ", strerror(errno));
        #endif
        return false;
    }
    impl->started = true;
    impl->stderr_thread = thread([p = impl.get()] {
        char buf[4096];
        while (auto n = subprocess_read_stderr(&p->proc, buf, sizeof buf)) {
            lock_guard<mutex> lk(p->err_mu);
            if (p->err_text.size() < 16384) p->err_text.append(buf, n);
        }
    });
    return true;
}

bool PipeProcess::WriteAll(const void *data, size_t len) {
    lock_guard<mutex> lk(impl->write_mu);
    if (!impl->started || !impl->proc.stdin_file) return false;
    if (len > 0 && fwrite(data, 1, len, impl->proc.stdin_file) != len) return false;
    return fflush(impl->proc.stdin_file) == 0;
}

bool PipeProcess::ReadDapMessage(string &body) {
    if (!impl->started) return false;
    size_t length = SIZE_MAX;
    string line;
    for (;;) {
        if (!impl->ReadLine(line)) return false;
        if (line.empty()) break;
        if (line.size() >= 15) {
            string prefix = line.substr(0, 15);
            for (auto &c : prefix) c = (char)tolower((unsigned char)c);
            if (prefix == "content-length:")
                length = strtoull(line.c_str() + 15, nullptr, 10);
        }
    }
    if (length == SIZE_MAX || length > (64u << 20)) return false;
    return impl->ReadExact(length, body);
}

void PipeProcess::CloseStdin() {
    lock_guard<mutex> lk(impl->write_mu);
    if (impl->started && impl->proc.stdin_file) {
        fclose(impl->proc.stdin_file);
        impl->proc.stdin_file = nullptr;
    }
}

void PipeProcess::Terminate() {
    if (impl->started && !impl->joined) subprocess_terminate(&impl->proc);
}

int PipeProcess::Wait() {
    if (!impl->started || impl->joined) return -1;
    CloseStdin();
    if (impl->stderr_thread.joinable()) impl->stderr_thread.join();
    int code = -1;
    if (subprocess_join(&impl->proc, &code)) code = -1;
    subprocess_destroy(&impl->proc);
    impl->joined = true;
    return code;
}

string PipeProcess::StderrText() {
    lock_guard<mutex> lk(impl->err_mu);
    return impl->err_text;
}

}  // namespace klang
