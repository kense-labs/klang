// K compiler — native test runner (`k test`).
// Discovers `*_test.k` / `test_*.k` files and zero-arg `fn test_*()` /
// `async fn test_*()` functions, executes each test in an isolated child
// process (TinyCC JIT by default or native C compiler with `--build`), and
// prints human-readable or `--json` test reports.
#pragma once

namespace klang {

struct DiscoveredTest {
    string file;       // Source file path.
    string fn_name;    // Qualified `test_*` function name, or "" to run the whole file.
    bool is_async = false;
    string label() const { return fn_name.empty() ? file : cat(file, "::", fn_name); }
};

inline void DiscoverFileTests(const string &file, vector<DiscoveredTest> &out) {
    string src;
    if (!LoadSource(file, src)) {
        out.push_back({ file, "", false });
        return;
    }
    Ast ast;
    ast.sink = [](const Diagnostic &) {};
    ast.sources.emplace_back(file, make_unique<string>(src));
    bool ok = true;
    try {
        Parser p(ast, ast.sources[0].first, *ast.sources[0].second, 0);
        p.ParseTop();
    } catch (const CompileError &) {
        ok = false;
    }
    if (!ok || !ast.errors.empty()) {
        // Keep broken files in the run list so execution reports the exact compiler error.
        out.push_back({ file, "", false });
        return;
    }
    bool has_main = false;
    vector<DiscoveredTest> fns;
    for (auto d : ast.topdecls) {
        if (auto fd = Is<FnDecl>(d)) {
            auto *sf = fd->sf;
            if (sf->is_async_main || sf->qname == "main") {
                has_main = true;
            } else if (!sf->isextern && !sf->isthread && sf->params.empty() &&
                       sf->name.starts_with("test_")) {
                fns.push_back({ file, string(sf->qname), sf->async_body != nullptr });
            }
        }
    }
    if (!fns.empty() && !has_main) {
        for (auto &t : fns) out.push_back(std::move(t));
    } else {
        out.push_back({ file, "", false });
    }
}

// Helper used by `Main` when invoked as an isolated `k test` child process
// for a single `fn test_*()` function. Synthesizes `fn ::main()` in memory so
// relative imports and source locations stay untouched and no temp files are
// written into the user's source tree.
inline bool BuildTestCaseOverlay(const string &filename, string &overlay_out) {
    auto fn = getenv("K_TEST_CASE_FN");
    if (!fn || !*fn) return false;
    string src;
    if (!LoadSource(filename, src)) return false;
    auto async_env = getenv("K_TEST_CASE_ASYNC");
    bool is_async = async_env && string_view(async_env) == "1";
    overlay_out = std::move(src);
    if (!overlay_out.empty() && overlay_out.back() != '\n') overlay_out += '\n';
    Append(overlay_out, "fn ::main() { ", fn, is_async ? "().join();" : "();", " }\n");
    return true;
}

inline int RunTest(const string &exe, const vector<string> &args) {
    bool list_only = false, use_build = false, fail_fast = false, json = false;
    bool debug = false, offline = false, verbose = false;
    string filter, stdlibdir, ccrequest, optflag;
    vector<string> inputs;

    for (size_t i = 0; i < args.size(); i++) {
        const auto &a = args[i];
        if (a == "--list") list_only = true;
        else if (a == "--build") use_build = true;
        else if (a == "--fail-fast") fail_fast = true;
        else if (a == "--json") json = true;
        else if (a == "--debug") debug = true;
        else if (a == "--offline") offline = true;
        else if (a == "-v") verbose = true;
        else if (a == "-O0" || a == "-O1" || a == "-O2" || a == "-O3") optflag = a;
        else if (a == "--filter" && i + 1 < args.size()) filter = args[++i];
        else if (a == "--stdlib" && i + 1 < args.size()) stdlibdir = args[++i];
        else if (a == "--cc" && i + 1 < args.size()) ccrequest = args[++i];
        else if (!a.empty() && a[0] == '-') {
            fprintf(stderr, "k test: unknown option %s (see k help test)\n", a.c_str());
            return 1;
        } else {
            inputs.push_back(a);
        }
    }
    if (inputs.empty()) inputs.push_back(".");

    vector<string> files;
    for (auto &inp : inputs) {
        string err;
        if (!CollectKFiles(inp, files, true, err)) {
            fprintf(stderr, "k test: %s\n", err.c_str());
            return 1;
        }
    }

    vector<DiscoveredTest> tests;
    for (auto &f : files) DiscoverFileTests(f, tests);

    vector<DiscoveredTest> selected;
    int filtered_out = 0;
    for (auto &t : tests) {
        if (!filter.empty() && t.label().find(filter) == string::npos) {
            filtered_out++;
            continue;
        }
        selected.push_back(std::move(t));
    }

    if (list_only) {
        if (json) {
            JsonOut j;
            j.BeginObject();
            j.Member("count", (int)selected.size());
            j.Key("tests");
            j.BeginArray();
            for (auto &t : selected) j.Str(t.label());
            j.EndArray();
            j.EndObject();
            fputs((j.s + "\n").c_str(), stdout);
        } else {
            for (auto &t : selected) printf("%s\n", t.label().c_str());
        }
        return 0;
    }

    string tmp_dir;
    if (use_build && !selected.empty()) {
        std::error_code ec;
        auto base = filesystem::temp_directory_path(ec) / "k-test-XXXXXX";
        tmp_dir = MakeBuildTempDir(base.string());
    }
    struct TempGuard {
        string dir;
        ~TempGuard() {
            if (!dir.empty()) {
                std::error_code ec;
                filesystem::remove_all(dir, ec);
            }
        }
    } guard { tmp_dir };

    if (!json) printf("running %d test%s\n", (int)selected.size(), selected.size() == 1 ? "" : "s");

    struct CaseResult {
        string label;
        bool passed = false;
        int64_t ms = 0;
        string output;
    };
    vector<CaseResult> results;
    int passed = 0, failed = 0, skipped = 0;
    auto suite_start = chrono::steady_clock::now();

    auto saved_fn = getenv("K_TEST_CASE_FN") ? string(getenv("K_TEST_CASE_FN")) : string();
    auto saved_async = getenv("K_TEST_CASE_ASYNC") ? string(getenv("K_TEST_CASE_ASYNC")) : string();

    for (size_t idx = 0; idx < selected.size(); idx++) {
        const auto &t = selected[idx];
        auto t0 = chrono::steady_clock::now();
        SetEnvVar("K_TEST_CASE_FN", t.fn_name);
        SetEnvVar("K_TEST_CASE_ASYNC", t.is_async ? "1" : "0");

        vector<string> common;
        if (!optflag.empty()) common.push_back(optflag);
        if (debug) common.push_back("--debug");
        if (offline) common.push_back("--offline");
        if (!stdlibdir.empty()) { common.push_back("--stdlib"); common.push_back(stdlibdir); }
        if (!ccrequest.empty()) { common.push_back("--cc"); common.push_back(ccrequest); }
        common.push_back("--color");
        common.push_back("never");

        ProcessResult r;
        if (use_build) {
            #ifdef _WIN32
                auto bin = (filesystem::path(tmp_dir) / cat("case_", idx, ".exe")).string();
            #else
                auto bin = (filesystem::path(tmp_dir) / cat("case_", idx)).string();
            #endif
            vector<string> bcmd = { exe, "build", "-o", bin };
            bcmd.insert(bcmd.end(), common.begin(), common.end());
            bcmd.push_back(t.file);
            auto br = RunProcess(bcmd);
            if (!br.started || br.code != 0) {
                r = std::move(br);
            } else {
                SetEnvVar("K_TEST_CASE_FN", "");
                SetEnvVar("K_TEST_CASE_ASYNC", "");
                r = RunProcess({ bin });
            }
        } else {
            vector<string> rcmd = { exe, "run" };
            rcmd.insert(rcmd.end(), common.begin(), common.end());
            rcmd.push_back(t.file);
            r = RunProcess(rcmd);
        }

        auto ms = chrono::duration_cast<chrono::milliseconds>(chrono::steady_clock::now() - t0).count();
        bool ok = r.started && r.code == 0;
        if (ok) passed++;
        else failed++;
        results.push_back({ t.label(), ok, (int64_t)ms, r.output });

        if (!json) {
            printf("test %s ... %s (%lld ms)\n", t.label().c_str(), ok ? "ok" : "FAILED",
                   (long long)ms);
            if ((!ok || verbose) && !r.output.empty()) {
                fputs(r.output.c_str(), stdout);
                if (r.output.back() != '\n') fputc('\n', stdout);
            }
        }
        if (!ok && fail_fast) {
            skipped = (int)(selected.size() - idx - 1);
            break;
        }
    }

    SetEnvVar("K_TEST_CASE_FN", saved_fn);
    SetEnvVar("K_TEST_CASE_ASYNC", saved_async);

    auto total_ms = chrono::duration_cast<chrono::milliseconds>(
        chrono::steady_clock::now() - suite_start).count();

    if (json) {
        JsonOut j;
        j.BeginObject();
        j.Member("ok", failed == 0);
        j.Member("passed", passed);
        j.Member("failed", failed);
        j.Member("skipped", skipped);
        j.Member("filtered_out", filtered_out);
        j.Member("duration_ms", (int64_t)total_ms);
        j.Key("tests");
        j.BeginArray();
        for (auto &cr : results) {
            j.BeginObject();
            j.Member("name", cr.label);
            j.Member("status", cr.passed ? "ok" : "failed");
            j.Member("duration_ms", cr.ms);
            if (!cr.output.empty()) j.Member("output", cr.output);
            j.EndObject();
        }
        j.EndArray();
        j.EndObject();
        fputs((j.s + "\n").c_str(), stdout);
    } else {
        printf("\ntest result: %s. %d passed; %d failed; %d skipped; %d filtered out (%lld ms)\n",
               failed == 0 ? "ok" : "FAILED", passed, failed, skipped, filtered_out,
               (long long)total_ms);
    }
    return failed == 0 ? 0 : 1;
}

}  // namespace klang
