// K compiler — built-in self-updater (`k update`).
// Resolves GitHub Releases (or a custom `--base-url` / `file://` mirror),
// verifies release archives in-process via SHA-256 (`Sha256File`), smoke-tests
// the extracted binary (`<new_k> version`), and atomically swaps the installed
// release directory with automatic rollback on failure.
#pragma once

namespace klang {

const char *CompilerVersion();

inline string UpdateTrim(string_view s) {
    size_t a = 0, b = s.size();
    while (a < b && (s[a] == ' ' || s[a] == '\t' || s[a] == '\r' || s[a] == '\n')) a++;
    while (b > a && (s[b - 1] == ' ' || s[b - 1] == '\t' || s[b - 1] == '\r' || s[b - 1] == '\n')) b--;
    return string(s.substr(a, b - a));
}

inline string DetectUpdatePlatform(string &os_out, string &arch_out, string &err) {
    #if defined(__APPLE__)
        os_out = "macos";
    #elif defined(__linux__)
        os_out = "linux";
    #elif defined(_WIN32)
        os_out = "windows";
    #else
        err = "unsupported operating system for k update";
        return {};
    #endif

    if (auto ov = getenv("KLANG_ARCH"); ov && *ov) {
        string v(ov);
        if (v != "arm64" && v != "x64") {
            err = cat("invalid KLANG_ARCH '", v, "' (expected arm64 or x64)");
            return {};
        }
        arch_out = v;
    } else {
        #if defined(__aarch64__) || defined(_M_ARM64)
            arch_out = "arm64";
        #elif defined(__x86_64__) || defined(_M_X64)
            arch_out = "x64";
            #ifdef __APPLE__
                auto r = RunProcess({ "sysctl", "-n", "sysctl.proc_translated" });
                if (r.started && r.code == 0 && UpdateTrim(r.output) == "1") arch_out = "arm64";
            #endif
        #else
            err = "unsupported CPU architecture for k update";
            return {};
        #endif
    }
    return cat(os_out, "-", arch_out);
}

inline bool SelectUpdateAsset(const string &platform, const string &profile, const string &version,
                              string &asset_out, string &note_out, string &err) {
    auto key = cat(platform, ":", profile);
    if (key == "macos-arm64:default") asset_out = cat("klang-", version, "-macos-arm64.tar.gz");
    else if (key == "macos-arm64:core") asset_out = cat("klang-", version, "-macos-arm64-core.tar.gz");
    else if (key == "macos-x64:default") asset_out = cat("klang-", version, "-macos-x64.tar.gz");
    else if (key == "linux-x64:default") asset_out = cat("klang-", version, "-linux-x64.tar.gz");
    else if (key == "linux-x64:cloud") asset_out = cat("klang-", version, "-linux-x64-cloud.tar.gz");
    else if (key == "linux-arm64:default") {
        note_out = "linux-arm64 publishes the cloud archive; selecting linux-arm64-cloud";
        asset_out = cat("klang-", version, "-linux-arm64-cloud.tar.gz");
    } else if (key == "linux-arm64:cloud") asset_out = cat("klang-", version, "-linux-arm64-cloud.tar.gz");
    else if (key == "windows-x64:default") asset_out = cat("klang-", version, "-windows-x64.zip");
    else if (profile == "default" || profile == "core" || profile == "cloud") {
        err = cat("profile '", profile, "' is not published for ", platform);
        return false;
    } else {
        err = cat("invalid profile '", profile, "' (expected default, core, or cloud)");
        return false;
    }
    return true;
}

inline bool DownloadUrlToFile(const string &url, const filesystem::path &dest,
                              bool is_api, bool verbose, string &err) {
    if (url.starts_with("file://")) {
        string raw = url.substr(7);
        #ifdef _WIN32
            if (raw.size() >= 3 && raw[0] == '/' && isalpha((unsigned char)raw[1]) && raw[2] == ':')
                raw.erase(raw.begin());
        #endif
        std::error_code ec;
        filesystem::copy_file(filesystem::path(raw), dest,
                              filesystem::copy_options::overwrite_existing, ec);
        if (ec) {
            err = cat("cannot copy ", raw, ": ", ec.message());
            return false;
        }
        return true;
    }

    auto token = getenv("GITHUB_TOKEN");
    auto curl = FindOnPath("curl");
    if (!curl.empty()) {
        vector<string> cmd = { curl };
        if (url.starts_with("https://")) {
            cmd.push_back("--proto");
            cmd.push_back("=https");
            cmd.push_back("--tlsv1.2");
        }
        cmd.push_back("-fLsS");
        if (is_api) {
            cmd.push_back("-H");
            cmd.push_back("Accept: application/vnd.github+json");
            cmd.push_back("-H");
            cmd.push_back("User-Agent: klang-updater");
            if (token && *token) {
                cmd.push_back("-H");
                cmd.push_back(cat("Authorization: Bearer ", token));
            }
        }
        cmd.push_back("-o");
        cmd.push_back(dest.string());
        cmd.push_back(url);
        auto r = RunProcess(cmd, "", verbose);
        if (!r.started || r.code != 0) {
            err = cat("download failed for ", url, r.output.empty() ? "" : cat(": ", UpdateTrim(r.output)));
            return false;
        }
        return true;
    }

    auto wget = FindOnPath("wget");
    if (!wget.empty()) {
        vector<string> cmd = { wget, "-q" };
        if (is_api) {
            cmd.push_back("--header=Accept: application/vnd.github+json");
            cmd.push_back("--header=User-Agent: klang-updater");
            if (token && *token) cmd.push_back(cat("--header=Authorization: Bearer ", token));
        }
        cmd.push_back("-O");
        cmd.push_back(dest.string());
        cmd.push_back(url);
        auto r = RunProcess(cmd, "", verbose);
        if (!r.started || r.code != 0) {
            err = cat("download failed for ", url, r.output.empty() ? "" : cat(": ", UpdateTrim(r.output)));
            return false;
        }
        return true;
    }

    #ifdef _WIN32
    auto ps = FindOnPath("powershell");
    if (!ps.empty()) {
        string script = cat("$ProgressPreference='SilentlyContinue'; "
                            "Invoke-WebRequest -UseBasicParsing -Uri '", url,
                            "' -OutFile '", dest.string(), "'");
        auto r = RunProcess({ ps, "-NoProfile", "-Command", script }, "", verbose);
        if (r.started && r.code == 0) return true;
        err = cat("download failed for ", url, r.output.empty() ? "" : cat(": ", UpdateTrim(r.output)));
        return false;
    }
    #endif

    err = "curl or wget is required on PATH to download releases";
    return false;
}

inline string ExtractFirstReleaseTagFromJson(const string &json_text) {
    Json root;
    try {
        root = ParseJson(json_text);
    } catch (...) {
        return {};
    }
    auto check_obj = [](const Json &obj) -> string {
        if (obj.kind != Json::OBJECT) return {};
        if (auto *draft = obj.Get("draft"); draft && draft->kind == Json::BOOL && draft->b)
            return {};
        return obj.Str("tag_name");
    };
    if (root.kind == Json::OBJECT) return check_obj(root);
    if (root.kind == Json::ARRAY) {
        for (auto &el : root.arr) {
            auto tag = check_obj(el);
            if (!tag.empty()) return tag;
        }
    }
    return {};
}

inline string LookupChecksumInSums(const string &sums_text, const string &asset_name) {
    for (size_t pos = 0; pos < sums_text.size();) {
        auto end = sums_text.find('\n', pos);
        if (end == string::npos) end = sums_text.size();
        auto line = UpdateTrim(string_view(sums_text).substr(pos, end - pos));
        pos = end + 1;
        if (line.empty() || line[0] == '#') continue;
        auto sp = line.find_first_of(" \t");
        if (sp == string::npos) continue;
        string hash = line.substr(0, sp);
        string name = UpdateTrim(string_view(line).substr(sp + 1));
        if (!name.empty() && name[0] == '*') name.erase(name.begin());
        if (name.starts_with("./")) name.erase(0, 2);
        if (name == asset_name) {
            for (char &c : hash) c = (char)tolower((unsigned char)c);
            return hash;
        }
    }
    return {};
}

inline bool ExtractReleaseArchive(const filesystem::path &archive, const filesystem::path &dest,
                                  bool verbose, string &err) {
    bool is_zip = archive.extension() == ".zip";
    string tar;
    #ifdef _WIN32
    // Prefer Windows' built-in bsdtar (supports .zip and drive-letter paths) over
    // Git Bash / MSYS GNU tar on PATH, which treats "C:" as a remote host.
    if (auto sysroot = getenv("SystemRoot"); sysroot && *sysroot) {
        auto win_tar = cat(sysroot, "\\System32\\tar.exe");
        if (FileExists(win_tar)) tar = std::move(win_tar);
    }
    #endif
    if (tar.empty()) tar = FindOnPath("tar");
    if (!tar.empty()) {
        vector<string> cmd = is_zip
            ? vector<string> { tar, "-xf", archive.string(), "-C", dest.string() }
            : vector<string> { tar, "-xzf", archive.string(), "-C", dest.string() };
        auto r = RunProcess(cmd, "", verbose);
        if (r.started && r.code == 0) return true;
        err = cat("failed to extract ", archive.filename().string(),
                  r.output.empty() ? "" : cat(": ", UpdateTrim(r.output)));
        return false;
    }
    #ifdef _WIN32
    if (is_zip) {
        auto ps = FindOnPath("powershell");
        if (!ps.empty()) {
            auto r = RunProcess({ ps, "-NoProfile", "-Command",
                                  cat("Expand-Archive -Force -Path '", archive.string(),
                                      "' -DestinationPath '", dest.string(), "'") }, "", verbose);
            if (r.started && r.code == 0) return true;
            err = cat("Expand-Archive failed: ", UpdateTrim(r.output));
            return false;
        }
    }
    #endif
    err = "tar is required on PATH to extract release archives";
    return false;
}

inline filesystem::path FindExtractedKBinary(const filesystem::path &extract_dir) {
    #ifdef _WIN32
        const string want = "k.exe";
    #else
        const string want = "k";
    #endif
    std::error_code ec;
    if (filesystem::is_regular_file(extract_dir / want, ec)) return extract_dir / want;
    for (filesystem::directory_iterator it(extract_dir, ec), end; !ec && it != end; it.increment(ec)) {
        std::error_code sec;
        if (it->is_directory(sec)) {
            auto cand = it->path() / want;
            if (filesystem::is_regular_file(cand, sec)) return cand;
        }
    }
    return {};
}

inline bool AtomicSwapInstallDir(const filesystem::path &src_dir, const filesystem::path &dest_dir,
                                 string &err, bool copy_stage = false) {
    std::error_code ec;
    if (dest_dir.has_parent_path()) {
        filesystem::create_directories(dest_dir.parent_path(), ec);
        if (ec) {
            err = cat("cannot create parent directory ", dest_dir.parent_path().string(), ": ", ec.message());
            return false;
        }
    }
    filesystem::path backup;
    bool had_existing = filesystem::exists(dest_dir, ec);
    if (had_existing) {
        auto stamp = (unsigned long long)chrono::steady_clock::now().time_since_epoch().count();
        backup = filesystem::path(cat(dest_dir.string(), ".bak.", stamp));
        filesystem::remove_all(backup, ec);
        ec.clear();
        filesystem::rename(dest_dir, backup, ec);
        if (ec) {
            err = cat("cannot back up existing installation ", dest_dir.string(), ": ", ec.message());
            return false;
        }
    }
    auto restore_backup = [&]() {
        if (!backup.empty()) {
            std::error_code rec;
            filesystem::remove_all(dest_dir, rec);
            filesystem::rename(backup, dest_dir, rec);
        }
    };
    ec.clear();
    if (copy_stage || (filesystem::rename(src_dir, dest_dir, ec), ec)) {
        // Cross-device rename (EXDEV): copy tree into a sibling staging dir, then rename atomically.
        auto stage = filesystem::path(cat(dest_dir.string(), ".new.",
                                          (unsigned long long)chrono::steady_clock::now().time_since_epoch().count()));
        std::error_code cec;
        filesystem::copy(src_dir, stage,
                         filesystem::copy_options::recursive | filesystem::copy_options::copy_symlinks, cec);
        if (!cec) filesystem::rename(stage, dest_dir, cec);
        if (cec) {
            std::error_code dec;
            filesystem::remove_all(stage, dec);
            restore_backup();
            err = cat("cannot install into ", dest_dir.string(), ": ", cec.message());
            return false;
        }
    }
    if (!backup.empty()) {
        std::error_code rec;
        filesystem::remove_all(backup, rec);
    }
    return true;
}

inline int RunUpdate(const string &exe, const vector<string> &args) {
    bool check_only = false, prerelease = false, force = false, json = false, verbose = false;
    string version = getenv("KLANG_VERSION") ? string(getenv("KLANG_VERSION")) : string();
    string profile = getenv("KLANG_PROFILE") ? string(getenv("KLANG_PROFILE")) : string("default");
    string dir_arg = getenv("KLANG_INSTALL_DIR") ? string(getenv("KLANG_INSTALL_DIR")) : string();
    string base_url = getenv("KLANG_BASE_URL") ? string(getenv("KLANG_BASE_URL")) : string();
    string api_url = "https://api.github.com/repos/kense-labs/klang";

    for (size_t i = 0; i < args.size(); i++) {
        const auto &a = args[i];
        if (a == "--check") check_only = true;
        else if (a == "--prerelease") prerelease = true;
        else if (a == "--force") force = true;
        else if (a == "--json") json = true;
        else if (a == "-v") verbose = true;
        else if (a == "--version" && i + 1 < args.size()) version = args[++i];
        else if (a == "--profile" && i + 1 < args.size()) profile = args[++i];
        else if (a == "--dir" && i + 1 < args.size()) dir_arg = args[++i];
        else if (a == "--base-url" && i + 1 < args.size()) base_url = args[++i];
        else if (a == "--api-url" && i + 1 < args.size()) api_url = args[++i];
        else {
            fprintf(stderr, "k update: unknown option %s (see k help update)\n", a.c_str());
            return 1;
        }
    }

    string os_name, arch_name, err;
    string platform = DetectUpdatePlatform(os_name, arch_name, err);
    if (platform.empty()) {
        fprintf(stderr, "k update: %s\n", err.c_str());
        return 1;
    }

    // Determine target install directory.
    filesystem::path install_dir;
    bool explicit_dir = !dir_arg.empty();
    if (explicit_dir) {
        install_dir = filesystem::path(AbsolutePath(dir_arg));
    } else {
        auto exe_dir = filesystem::path(AbsolutePath(DirOf(exe)));
        std::error_code ec;
        if (filesystem::is_regular_file(exe_dir / "stdlib" / "std.k", ec))
            install_dir = exe_dir;
        else
            install_dir = filesystem::path(AbsolutePath(KlangHome())) / "current";
    }

    if (!check_only && !explicit_dir) {
        std::error_code ec;
        if (filesystem::is_regular_file(install_dir / "CMakeCache.txt", ec)) {
            fprintf(stderr, "k update: refusing to overwrite CMake build directory %s; "
                            "pass --dir <path> to install into a release directory\n",
                    install_dir.string().c_str());
            return 1;
        }
    }

    std::error_code ec;
    auto tmp_root = filesystem::path(MakeBuildTempDir((filesystem::temp_directory_path(ec) / "k-update-XXXXXX").string()));
    struct TmpClean {
        filesystem::path dir;
        ~TmpClean() {
            std::error_code rec;
            if (!dir.empty()) filesystem::remove_all(dir, rec);
        }
    } tmp_guard { tmp_root };

    // Resolve target release version when not given explicitly.
    while (!api_url.empty() && api_url.back() == '/') api_url.pop_back();
    bool resolved_from_prerelease = false;
    if (version.empty()) {
        auto api_file = tmp_root / "release.json";
        if (!prerelease) {
            string dl_err;
            if (DownloadUrlToFile(cat(api_url, "/releases/latest"), api_file, true, verbose, dl_err)) {
                string body;
                if (LoadSource(api_file.string(), body)) version = ExtractFirstReleaseTagFromJson(body);
            }
        }
        if (version.empty()) {
            string dl_err;
            if (!DownloadUrlToFile(cat(api_url, "/releases?per_page=10"), api_file, true, verbose, dl_err)) {
                fprintf(stderr, "k update: failed to query releases: %s\n", dl_err.c_str());
                return 1;
            }
            string body;
            if (LoadSource(api_file.string(), body)) version = ExtractFirstReleaseTagFromJson(body);
            if (!version.empty() && !prerelease) resolved_from_prerelease = true;
        }
        if (version.empty()) {
            fprintf(stderr, "k update: could not determine latest release tag (pass --version <tag>)\n");
            return 1;
        }
    }

    string asset, note;
    if (!SelectUpdateAsset(platform, profile, version, asset, note, err)) {
        fprintf(stderr, "k update: %s\n", err.c_str());
        return 1;
    }

    string current = CompilerVersion();
    bool up_to_date = (current == version);

    if (check_only || (up_to_date && !force)) {
        if (json) {
            JsonOut j;
            j.BeginObject();
            j.Member("current_version", current);
            j.Member("target_version", version);
            j.Member("up_to_date", up_to_date);
            j.Member("updated", false);
            j.Member("platform", platform);
            j.Member("profile", profile);
            j.Member("asset", asset);
            j.Member("install_dir", install_dir.generic_string());
            j.EndObject();
            fputs((j.s + "\n").c_str(), stdout);
        } else if (up_to_date) {
            printf("k is already up to date (%s)\n", current.c_str());
        } else {
            printf("Update available: %s -> %s (%s)\n", current.c_str(), version.c_str(), asset.c_str());
            printf("Run `k update` to install into %s\n", install_dir.generic_string().c_str());
        }
        return 0;
    }

    while (!base_url.empty() && base_url.back() == '/') base_url.pop_back();
    string dl_base = base_url.empty()
        ? cat("https://github.com/kense-labs/klang/releases/download/", version)
        : base_url;

    auto dl_dir = tmp_root / "download";
    auto extract_dir = tmp_root / "extract";
    filesystem::create_directories(dl_dir, ec);
    filesystem::create_directories(extract_dir, ec);
    auto archive_path = dl_dir / asset;
    auto sums_path = dl_dir / "SHA256SUMS";

    if (!json) {
        if (resolved_from_prerelease)
            printf("No stable release found; selecting latest preview release %s\n", version.c_str());
        if (!note.empty()) printf("Note: %s\n", note.c_str());
        printf("Downloading %s (%s, %s)...\n", asset.c_str(), version.c_str(), platform.c_str());
    }
    if (!DownloadUrlToFile(cat(dl_base, "/", asset), archive_path, false, verbose, err)) {
        fprintf(stderr, "k update: %s\n", err.c_str());
        return 1;
    }
    string sums_text;
    if (!DownloadUrlToFile(cat(dl_base, "/SHA256SUMS"), sums_path, false, verbose, err) ||
        !LoadSource(sums_path.string(), sums_text)) {
        fprintf(stderr, "k update: %s\n", err.empty() ? "cannot read downloaded SHA256SUMS" : err.c_str());
        return 1;
    }
    auto expected_sha = LookupChecksumInSums(sums_text, asset);
    if (expected_sha.empty()) {
        fprintf(stderr, "k update: no checksum entry for '%s' in SHA256SUMS\n", asset.c_str());
        return 1;
    }
    auto actual_sha = Sha256File(archive_path);
    if (!actual_sha || *actual_sha != expected_sha) {
        fprintf(stderr, "k update: SHA-256 verification failed for %s (expected %s, got %s)\n",
                asset.c_str(), expected_sha.c_str(), actual_sha ? actual_sha->c_str() : "<read error>");
        return 1;
    }
    if (!json) printf("Verified SHA-256 checksum (%s)\n", expected_sha.c_str());

    if (!ExtractReleaseArchive(archive_path, extract_dir, verbose, err)) {
        fprintf(stderr, "k update: %s\n", err.c_str());
        return 1;
    }
    auto new_k = FindExtractedKBinary(extract_dir);
    if (new_k.empty()) {
        fprintf(stderr, "k update: extracted archive did not contain a 'k' executable\n");
        return 1;
    }
    #ifndef _WIN32
        filesystem::permissions(new_k,
            filesystem::perms::owner_exec | filesystem::perms::group_exec | filesystem::perms::others_exec,
            filesystem::perm_options::add, ec);
    #endif

    auto ver_run = RunProcess({ new_k.string(), "version" });
    string installed_ver = UpdateTrim(ver_run.output);
    if (!ver_run.started || ver_run.code != 0 || installed_ver.empty()) {
        fprintf(stderr, "k update: '%s version' failed after extraction\n", new_k.string().c_str());
        return 1;
    }

    auto payload_dir = new_k.parent_path();
    if (!AtomicSwapInstallDir(payload_dir, install_dir, err)) {
        fprintf(stderr, "k update: %s\n", err.c_str());
        return 1;
    }

    if (json) {
        JsonOut j;
        j.BeginObject();
        j.Member("current_version", current);
        j.Member("target_version", version);
        j.Member("installed_version", installed_ver);
        j.Member("up_to_date", false);
        j.Member("updated", true);
        j.Member("sha256", expected_sha);
        j.Member("platform", platform);
        j.Member("profile", profile);
        j.Member("asset", asset);
        j.Member("install_dir", install_dir.generic_string());
        j.EndObject();
        fputs((j.s + "\n").c_str(), stdout);
    } else {
        printf("Updated k: %s -> %s (%s)\n", current.c_str(), installed_ver.c_str(),
               install_dir.generic_string().c_str());
    }
    return 0;
}

}  // namespace klang
