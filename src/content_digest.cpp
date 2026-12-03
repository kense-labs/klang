#include "content_digest.h"
#include "selfhost_bridge.h"

#include <array>
#include <fstream>

namespace klang {

std::string Sha256(std::string_view contents) {
    selfhost::Session sh;
    selfhost::HostOut().clear();
    klang_sh_sha256(selfhost::Slice(contents));
    return selfhost::HostOut();
}

std::optional<std::string> Sha256File(const std::filesystem::path &path) {
    std::error_code error;
    if (!std::filesystem::is_regular_file(path, error)) return {};
    std::ifstream file(path, std::ios::binary);
    if (!file) return {};
    selfhost::Session sh;
    klang_sh_sha256_init();
    std::array<char, 32 * 1024> buffer;
    while (file.read(buffer.data(), buffer.size()))
        klang_sh_sha256_update(selfhost::Slice(std::string_view(buffer.data(), buffer.size())));
    if (!file.eof() || file.bad()) return {};
    klang_sh_sha256_update(selfhost::Slice(std::string_view(buffer.data(), static_cast<size_t>(file.gcount()))));
    selfhost::HostOut().clear();
    klang_sh_sha256_finish();
    return selfhost::HostOut();
}

}  // namespace klang
