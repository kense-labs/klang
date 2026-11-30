// K compiler — environment diagnostics (`k doctor`).
// Checks compiler binary, stdlib, TinyCC JIT runtime, C toolchain, cmake, git,
// builtin packages, WASI SDK / wasmtime, lldb-dap, and K_HOME cache health.
#pragma once

namespace klang {

inline int RunDoctor(const string &exe, const vector<string> &args) {
    bool json = false;
    string ccrequest, stdlibdir, lldb_override;
    for (size_t i = 0; i < args.size(); i++) {
        const auto &a = args[i];
        if (a == "--json") json = true;
        else if (a == "--cc" && i + 1 < args.size()) ccrequest = args[++i];
        else if (a == "--stdlib" && i + 1 < args.size()) stdlibdir = args[++i];
        else if (a == "--lldb-dap" && i + 1 < args.size()) lldb_override = args[++i];
        else {
            fprintf(stderr, "k doctor: unknown option %s (see k help doctor)\n", a.c_str());
            return 1;
        }
    }

    struct Check {
        string name;
        string status;  // "ok", "warn", "fail"
        string detail;
        string hint;
    };
    vector<Check> checks;
    auto add = [&](string name, string status, string detail, string hint = "") {
        checks.push_back({ std::move(name), std::move(status), std::move(detail), std::move(hint) });
    };

    // 1. Compiler binary & version
    string ext_desc = RegisteredCompilerExtensions().empty() ? "pure core" : "extensions enabled";
    add("compiler", "ok", cat("k ", CompilerVersion(), " (runtime ", RuntimeVersion(), ", ", ext_desc, ") at ", exe));

    // 2. Standard library
    string found_stdlib;
    if (!stdlibdir.empty()) {
        auto d = filesystem::path(cat(stdlibdir, "/")).lexically_normal().generic_string();
        if (FileExists(cat(d, "std.k"))) found_stdlib = d;
    } else {
        for (auto &d : StdlibDirs("", exe)) {
            if (FileExists(cat(d, "std.k"))) {
                found_stdlib = d;
                break;
            }
        }
    }
    if (!found_stdlib.empty())
        add("stdlib", "ok", found_stdlib);
    else
        add("stdlib", "fail", "stdlib/std.k not found", "set K_STDLIB or pass --stdlib <dir>");

    // 3. TinyCC JIT runtime (tcclib)
    auto jitlib = JitLibPath(DirOf(exe));
    if (!jitlib.empty() && FileExists(cat(jitlib, "/include/stddef.h")))
        add("jit_runtime", "ok", jitlib);
    else
        add("jit_runtime", "fail", "tcclib/include/stddef.h not found",
            "keep tcclib/ beside the k binary or set K_TCCLIB");

    // 4. C toolchain, cmake, git
    try {
        auto tools = FindTools(ccrequest, false);
        if (tools.havecc)
            add("c_compiler", "ok", cat(tools.cc.desc, " (", tools.cc.cc, ")"));
        else if (!ccrequest.empty())
            add("c_compiler", "fail", cat("requested C compiler not found: ", ccrequest),
                "pass a valid --cc or check K_CC");
        else
            add("c_compiler", "warn", "no C compiler found",
                "install Xcode Command Line Tools (macOS), clang/gcc (Linux), or Visual Studio Build Tools (Windows)");
        if (!tools.cmake.path.empty())
            add("cmake", "ok", cat(tools.cmake.version, " (", tools.cmake.path, ")"));
        else
            add("cmake", "warn", "cmake not found on PATH", "install CMake 3.27+ to build CMake native packages");
        if (!tools.git.path.empty())
            add("git", "ok", cat(tools.git.version, " (", tools.git.path, ")"));
        else
            add("git", "warn", "git not found on PATH", "install git to fetch remote K packages");
    } catch (const CompileError &e) {
        add("c_compiler", "fail", e.msg, "pass a valid --cc or check K_CC");
    }

    // 5. Builtin packages
    vector<string> builtins;
    for (auto &e : BlessedTable())
        if (BuiltinLookup(e.package)) builtins.push_back(e.import);
    if (!builtins.empty()) {
        string bl;
        for (size_t i = 0; i < builtins.size(); i++) Append(bl, i ? ", " : "", builtins[i]);
        add("builtin_packages", "ok", bl);
    } else {
        add("builtin_packages", "ok", "none (core-only build; native packages build on demand)");
    }

    // 6. Optional WASI target (WASI_SDK_PATH & wasmtime)
    auto wasi_env = getenv("WASI_SDK_PATH");
    string wasi_clang;
    if (wasi_env && *wasi_env) {
        #ifdef _WIN32
            auto c = cat(wasi_env, "\\bin\\clang.exe");
        #else
            auto c = cat(wasi_env, "/bin/clang");
        #endif
        if (FileExists(c)) wasi_clang = c;
    }
    auto wasmtime = FindOnPath("wasmtime");
    if (!wasi_clang.empty())
        add("wasi", "ok", cat("WASI SDK clang=", wasi_clang,
                              wasmtime.empty() ? " (wasmtime not on PATH)" : cat(", wasmtime=", wasmtime)));
    else
        add("wasi", "warn", "WASI_SDK_PATH not configured (optional)",
            "set WASI_SDK_PATH to build wasm32-wasip1 modules");

    // 7. Optional DAP debugger (lldb-dap)
    auto lldb_dap = !lldb_override.empty()
        ? (FileExists(lldb_override) ? lldb_override : FindOnPath(lldb_override))
        : dap::FindLldbDap("");
    if (!lldb_dap.empty())
        add("debugger", "ok", cat("lldb-dap at ", lldb_dap));
    else
        add("debugger", "warn", "lldb-dap not found (optional)",
            "install LLVM/Xcode for `k dap` debugging or set K_LLDB_DAP");

    // 8. K_HOME & cache
    filesystem::path home(AbsolutePath(KlangHome()));
    std::error_code ec;
    filesystem::create_directories(home, ec);
    if (ec) {
        add("k_home", "fail", cat("cannot create ", home.string(), ": ", ec.message()),
            "set K_HOME to a writable directory");
    } else {
        auto bytes = CacheBytes(home);
        add("k_home", "ok", cat(home.generic_string(), " (", (unsigned long long)bytes, " bytes)"));
    }

    int failures = 0, warnings = 0;
    for (auto &c : checks) {
        if (c.status == "fail") failures++;
        else if (c.status == "warn") warnings++;
    }

    if (json) {
        JsonOut j;
        j.BeginObject();
        j.Member("ok", failures == 0);
        j.Member("failures", failures);
        j.Member("warnings", warnings);
        j.Key("checks");
        j.BeginArray();
        for (auto &c : checks) {
            j.BeginObject();
            j.Member("name", c.name);
            j.Member("status", c.status);
            j.Member("detail", c.detail);
            if (!c.hint.empty()) j.Member("hint", c.hint);
            j.EndObject();
        }
        j.EndArray();
        j.EndObject();
        fputs((j.s + "\n").c_str(), stdout);
    } else {
        printf("K toolchain doctor (%s)\n\n", CompilerVersion());
        for (auto &c : checks) {
            printf("  [%4s] %-17s %s\n", c.status.c_str(), c.name.c_str(), c.detail.c_str());
            if (!c.hint.empty()) printf("         hint: %s\n", c.hint.c_str());
        }
        printf("\nSummary: %d passed, %d warning(s), %d failure(s)\n",
               (int)checks.size() - warnings - failures, warnings, failures);
    }
    return failures == 0 ? 0 : 1;
}

}  // namespace klang
