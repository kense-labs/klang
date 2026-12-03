#include "includes.h"
#include "utils.h"
#include "shared_library.h"
#include "content_digest.h"

#include <fstream>

#ifdef _WIN32
    #define WIN32_LEAN_AND_MEAN
    #define NOMINMAX
    #include <windows.h>
#else
    #include <dlfcn.h>
#endif

namespace klang {

VerifiedFile::VerifiedFile(const string &path, string_view expected_sha256) {
    std::error_code ec;
    if (!std::filesystem::is_regular_file(std::filesystem::path(path), ec))
        throw CompileError { cat("cannot read native input ", path) };
    std::ifstream input(path, std::ios::binary | std::ios::ate);
    auto length = input.tellg();
    if (length < 0 || static_cast<uint64_t>(length) > string().max_size())
        throw CompileError { cat("cannot read native input ", path) };
    string bytes(static_cast<size_t>(length), '\0');
    input.seekg(0);
    if ((!bytes.empty() && !input.read(bytes.data(), static_cast<std::streamsize>(bytes.size()))) ||
        input.peek() != std::char_traits<char>::eof() || input.bad())
        throw CompileError { cat("cannot read native input ", path) };
    if (Sha256(bytes) != expected_sha256)
        throw ArtifactChanged { { cat("native input changed before loading: ", path) } };

    static std::atomic<uint64_t> sequence;
    auto stamp = std::chrono::high_resolution_clock::now().time_since_epoch().count();
    auto parent = std::filesystem::temp_directory_path();
    for (int attempt = 0; attempt < 100; ++attempt) {
        auto candidate = parent / cat("klang-verified-", expected_sha256.substr(0, 16), "-", stamp,
                                      "-", sequence.fetch_add(1, std::memory_order_relaxed));
        if (std::filesystem::create_directory(candidate, ec)) {
            directory = std::move(candidate);
            break;
        }
        if (ec != std::errc::file_exists)
            throw CompileError { cat("cannot create a private native snapshot: ", ec.message()) };
        ec.clear();
    }
    if (directory.empty()) throw CompileError { "cannot allocate a private native snapshot directory" };
    captured = (directory / std::filesystem::path(path).filename()).string();
    try {
        {
            std::ofstream output(captured, std::ios::binary | std::ios::trunc);
            if (!bytes.empty()) output.write(bytes.data(), static_cast<std::streamsize>(bytes.size()));
            output.close();
            if (!output) throw CompileError { cat("cannot write native snapshot ", captured) };
        }
        std::filesystem::permissions(directory, std::filesystem::perms::owner_all,
                                     std::filesystem::perm_options::replace, ec);
        if (ec) throw CompileError { cat("cannot protect native snapshot directory: ", ec.message()) };
        std::filesystem::permissions(captured, std::filesystem::perms::owner_read,
                                     std::filesystem::perm_options::replace, ec);
        if (ec) throw CompileError { cat("cannot protect native snapshot: ", ec.message()) };
    } catch (...) {
        std::filesystem::remove_all(directory, ec);
        throw;
    }
}

VerifiedFile::~VerifiedFile() {
    if (directory.empty()) return;
    std::error_code ec;
    std::filesystem::permissions(directory, std::filesystem::perms::owner_all,
                                 std::filesystem::perm_options::replace, ec);
    std::filesystem::remove_all(directory, ec);
}

SharedLibrary::SharedLibrary(const string &path) { Open(path); }

SharedLibrary::SharedLibrary(const string &path, string_view expected_sha256)
    : verified(make_unique<VerifiedFile>(path, expected_sha256)) {
    Open(verified->Path());
}

void SharedLibrary::Open(const string &path) {
    #ifdef _WIN32
        auto wide = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path.c_str(), -1, nullptr, 0);
        if (!wide) throw CompileError { cat("invalid UTF-8 library path ", path) };
        vector<wchar_t> wpath((size_t)wide);
        if (!MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path.c_str(), -1, wpath.data(), wide))
            throw CompileError { cat("invalid UTF-8 library path ", path) };
        DWORD old_mode = 0;
        bool restored = SetThreadErrorMode(SEM_FAILCRITICALERRORS | SEM_NOOPENFILEERRORBOX, &old_mode) != 0;
        handle = LoadLibraryW(wpath.data());
        DWORD load_err = handle ? 0 : GetLastError();
        if (restored) SetThreadErrorMode(old_mode, nullptr);
        if (!handle)
            throw CompileError { cat("cannot load ", path, " (Windows error ", (unsigned)load_err, ")") };
    #else
        handle = dlopen(path.c_str(), RTLD_NOW | RTLD_LOCAL);
        if (!handle) {
            auto why = dlerror();
            throw CompileError { cat("cannot load ", path, ": ", why ? why : "unknown error") };
        }
    #endif
}

SharedLibrary::~SharedLibrary() {
    if (!handle) return;
    #ifdef _WIN32
        FreeLibrary(static_cast<HMODULE>(handle));
    #else
        dlclose(handle);
    #endif
}

void *SharedLibrary::Symbol(const char *name) const {
    #ifdef _WIN32
        return reinterpret_cast<void *>(GetProcAddress(static_cast<HMODULE>(handle), name));
    #else
        return dlsym(handle, name);
    #endif
}

// The table's entry, as native.h's k_symbols.c lays it out.
struct KlangSymbolEntry {
    const char *name;
    const void *addr;
};

bool LoadSharedSymbols(const string &path, vector<pair<string, const void *>> &out, string &err) {
    try {
        SharedLibrary lib(path);
        using TableFn = const KlangSymbolEntry *(*)();
        auto table = reinterpret_cast<TableFn>(lib.Symbol("k_symbols"));
        if (!table) throw CompileError { cat(path, " has no k_symbols table") };
        for (auto e = table(); e->name; e++) out.emplace_back(e->name, e->addr);
        lib.handle = nullptr;
        return true;
    } catch (const CompileError &e) {
        err = e.msg;
        return false;
    }
}

}  // namespace klang
