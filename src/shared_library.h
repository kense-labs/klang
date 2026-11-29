// Native library ownership shared by the JIT and optional native extensions.
#pragma once

#include <filesystem>
#include <memory>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace klang {

// A native input captured after checking its locked contents. The private
// snapshot, not the mutable source path, is what a native loader opens.
class VerifiedFile {
    std::filesystem::path directory;
    std::string captured;
public:
    VerifiedFile(const std::string &path, std::string_view expected_sha256);
    ~VerifiedFile();
    VerifiedFile(const VerifiedFile &) = delete;
    VerifiedFile &operator=(const VerifiedFile &) = delete;
    const std::string &Path() const { return captured; }
};

struct ArtifactChanged : CompileError {};

class SharedLibrary {
    void *handle = nullptr;
    std::unique_ptr<VerifiedFile> verified;
    void Open(const std::string &path);
public:
    explicit SharedLibrary(const std::string &path);
    SharedLibrary(const std::string &path, std::string_view expected_sha256);
    ~SharedLibrary();
    SharedLibrary(const SharedLibrary &) = delete;
    SharedLibrary &operator=(const SharedLibrary &) = delete;
    void *Symbol(const char *name) const;

    // The JIT's native symbols stay valid for the process lifetime.
    friend bool LoadSharedSymbols(const std::string &,
                                  std::vector<std::pair<std::string, const void *>> &, std::string &);
};

// Append the names and addresses from a JIT package's k_symbols table.
// On failure, return false and put the loader error in err.
bool LoadSharedSymbols(const std::string &path,
                       std::vector<std::pair<std::string, const void *>> &out, std::string &err);

}  // namespace klang
