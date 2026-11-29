// The in-process C backend: instead of writing the generated C out for
// another compiler to build, hand it to TinyCC, which compiles it into this
// process's memory and calls its main. That is what happens when no `-o` is
// given ("JIT mode"). TinyCC is vendored under third_party/tinycc and built
// into every compiler.

#pragma once

#include "libtcc.h"
#include "jit_runtime.h"
#include "build_paths.h"   // K_TCC_LIB_PATH, K_STDLIB_PATH
#include <filesystem>

namespace klang {

// Where TinyCC's own headers and its libtcc1 support archive were staged: an
// explicit override for a moved build tree, next to the compiler binary for an
// installed one, and otherwise the directory CMake wrote them to.
inline string JitLibPath(const string &exedir) {
    if (auto env = getenv("K_TCCLIB")) return env;
    #ifdef K_TCC_LIB_PATH
        auto staged = string(K_TCC_LIB_PATH);
    #else
        auto staged = string();
    #endif
    auto beside = cat(exedir, "tcclib");
    // Installed next to the binary wins, so a copied build tree keeps working
    // even though the configure-time path still exists on this machine.
    if (auto f = fopen(cat(beside, "/include/tccdefs.h").c_str(), "rb")) {
        fclose(f);
        return beside;
    }
    return staged;
}

// TinyCC reports through a callback rather than a return value, so its
// diagnostics are collected and raised as one CompileError.
inline void JitDiag(void *opaque, const char *msg) {
    Append(*(string *)opaque, msg, "\n");
}

// Backtrace formatter for `k run --debug`: maps TinyCC's C symbol names back to
// K function names and hides host/runtime frames around the JIT call stack.
struct JitBacktraceCtx {
    const unordered_map<string, string> *knames = nullptr;
    bool printed_header = false;
    int shown = 0;
};

inline int JitBacktraceCallback(void *opaque, void * /*pc*/, const char *file, int line,
                                const char *func, const char *msg) {
    auto *ctx = (JitBacktraceCtx *)opaque;
    if (msg && *msg) {
        const char *m = msg;
        if (strncmp(m, "RUNTIME ERROR: ", 15) == 0) m += 15;
        fprintf(stderr, "klang runtime error: %s\n", m);
    }
    if ((!file || !*file) && (!func || !*func)) {
        // Host frames below the first JIT frame are skipped; once we exit JIT
        // frames above main, stop unwinding.
        return ctx->shown == 0 ? 1 : 0;
    }
    string_view raw_fn = func ? string_view(func) : string_view();
    string_view stripped = (!raw_fn.empty() && raw_fn[0] == '_') ? raw_fn.substr(1) : raw_fn;
    if (raw_fn == "main" || raw_fn == "_main") return 0;
    string display;
    bool is_k_fn = false;
    if (ctx->knames) {
        if (auto it = ctx->knames->find(string(raw_fn)); it != ctx->knames->end()) {
            display = it->second;
            is_k_fn = true;
        } else if (auto it2 = ctx->knames->find(string(stripped)); it2 != ctx->knames->end()) {
            display = it2->second;
            is_k_fn = true;
        }
    }
    if (!is_k_fn && file && strcmp(file, "<k-generated>") == 0) return 1;
    if (display.empty()) display = raw_fn.empty() ? "???" : string(raw_fn);
    if (!ctx->printed_header) {
        fputs("stack backtrace:\n", stderr);
        ctx->printed_header = true;
    }
    const char *tag = ctx->shown == 0 ? "at" : "by";
    if (file && *file && line > 0)
        fprintf(stderr, "  %s %s (%s:%d)\n", tag, display.c_str(), file, line);
    else
        fprintf(stderr, "  %s %s\n", tag, display.c_str());
    fflush(stderr);
    ctx->shown++;
    if (display == "main" || raw_fn == "main_g" || stripped == "main_g") return 0;
    return 1;
}

inline void JitRuntimeErrorBacktrace(void *fp, void *ip) {
    tcc_backtrace_from(fp, ip, nullptr);
}

// Compiles `csrc` into this process's memory, ready for RunJit. `symbols`
// holds the C functions of the packages' native parts the program reaches, by
// name (native.h, builtin.h): from the tables compiled in with builtin
// packages, or loaded from the libraries built for the others. When `debug_bt`
// is true (`k run --debug`), TinyCC emits in-memory line/symbol tables and
// installs its crash backtracer.
inline TCCState *CompileJit(const string &csrc, const string &libpath,
                            const vector<pair<string, const void *>> &symbols,
                            bool debug_bt = false) {
    string diags;
    auto s = tcc_new();
    if (!s) throw CompileError { "libtcc: out of memory" };
    tcc_set_error_func(s, &diags, JitDiag);
    // Both the header search path and the library search path are derived from
    // this, so it has to be set before the output type that reads them.
    tcc_set_lib_path(s, libpath.c_str());
    tcc_set_options(s, "-nostdinc -nostdlib -Wl,-nostdlib");
    if (debug_bt) tcc_set_options(s, "-bt64");
    tcc_add_sysinclude_path(s, cat(libpath, "/klang/include").c_str());
    tcc_add_sysinclude_path(s, cat(libpath, "/include").c_str());
    auto fail = [&](const char *what) {
        auto msg = cat("libtcc: ", what, "\n", diags);
        tcc_delete(s);
        throw CompileError { msg };
    };
    if (tcc_set_output_type(s, TCC_OUTPUT_MEMORY) < 0) fail("cannot target memory");
    // TinyCC's compiler helpers come only from this build's bundled archive.
    #ifdef _WIN32
        auto support = cat(libpath, "/lib/libtcc1.a");
    #else
        auto support = cat(libpath, "/libtcc1.a");
    #endif
    for (auto p = k_jit_symbols(); p->name; ++p)
        tcc_add_symbol(s, p->name, p->address);
    for (auto &[name, addr] : symbols) tcc_add_symbol(s, name.c_str(), addr);
    if (tcc_compile_string(s, csrc.c_str()) < 0) fail("compiling the generated C failed");
    if (tcc_add_file(s, support.c_str()) < 0) fail("loading compiler support failed");
    if (tcc_relocate(s) < 0) fail("relocating the generated C failed");
    tcc_set_error_func(s, nullptr, nullptr);   // diags goes out of scope.
    return s;
}

// Calls the main of a program CompileJit compiled, returning what it returned
// or exited with, and frees it. `progargs` become the program's argv after
// argv[0]. When `knames` is non-null (`k run --debug`), formats K backtraces
// on runtime check failures and crashes.
inline int RunJit(TCCState *s, const string &progname, const vector<string> &progargs,
                  const unordered_map<string, string> *knames = nullptr) {
    auto fail = [&](const char *what) {
        tcc_delete(s);
        throw CompileError { cat("libtcc: ", what) };
    };
    auto entry = (int (*)(int, char **))tcc_get_symbol(s, "main");
    auto cleanup = (void (*)(void))tcc_get_symbol(s, "k_jit_cleanup");
    if (!entry || !cleanup) fail("cannot find the program entry points");
    std::error_code patherror;
    auto root = filesystem::absolute(filesystem::path(progname), patherror).parent_path();
    if (patherror) fail("cannot locate the entry source directory");
    auto bytes = root.generic_u8string();
    string resource_dir((const char *)bytes.data(), bytes.size());
    if (resource_dir.empty() || resource_dir.back() != '/') resource_dir += '/';
    // The runtime hands these to the program's main, which takes them as C main
    // does: an array of writable pointers. Hence the mutable copies.
    auto name = progname;
    auto args = progargs;
    vector<char *> argv;
    argv.push_back(name.data());
    for (auto &a : args) argv.push_back(a.data());
    argv.push_back(nullptr);
    JitBacktraceCtx bt_ctx;
    if (knames) {
        bt_ctx.knames = knames;
        tcc_set_backtrace_func(s, &bt_ctx, JitBacktraceCallback);
        k_jit_set_backtrace_hook(JitRuntimeErrorBacktrace);
    }
    auto code = k_jit_run(entry, cleanup, (int)argv.size() - 1, argv.data(),
                              resource_dir.c_str());
    if (knames) {
        k_jit_set_backtrace_hook(nullptr);
        tcc_set_backtrace_func(s, nullptr, nullptr);
    }
    tcc_delete(s);
    return code;
}

}  // namespace klang
