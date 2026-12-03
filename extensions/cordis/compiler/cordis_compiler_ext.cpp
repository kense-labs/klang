// Cordis compiler & LSP extension adapter.
// Linked into `k` ONLY when K_ENABLE_CORDIS=ON; the K language core interacts
// solely through the generic SPI in src/compiler_extension.h.
#include "includes.h"
#include "resolve_cli.h"
#include "utils.h"
#include "paths.h"
#include "json.h"
#include "shared_library.h"
#include "compiler_extension.h"
#include "cordis_diagnostics.h"
#include "cordis_paths.h"
#include "k_host.h"
#include <cstdlib>
#include <cstring>

namespace klang::cordis_ext {
namespace {

static CompilerExtensionError ToExtensionError(const cordis::GraphError &e) {
    CompilerExtensionError out;
    out.msg = e.msg;
    out.source = "cordis";
    out.detail_key = "cordis";
    out.detail_json = e.Data();
    return out;
}

static string EscapeCString(string_view s) {
    string r = "\"";
    for (unsigned char c : s) {
        if (c == '\\' || c == '"') r += '\\';
        r += (char)c;
    }
    r += "\"";
    return r;
}

class CordisCompileSession final : public CompilerSession {
    CordisDiagnostics diagnostics;
    shared_ptr<const CordisDiagnosticProvider> provider;
    string identity;
    string document;

public:
    CordisCompileSession(const string &manifest, const string &exe, const string &lock) {
        try {
            diagnostics = CordisDiagnostics::Load(manifest, exe, lock);
        } catch (const cordis::GraphError &e) {
            throw ToExtensionError(e);
        }
        provider = diagnostics.Pin();
        if (auto &g = diagnostics.ActiveGraph()) {
            identity = g->identity;
            document = g->Document();
        }
    }

    bool HasInspector() const override { return provider != nullptr; }
    string_view CacheIdentity() const override { return identity; }

    string ExtraCDeclarations() const override {
        if (document.empty()) return {};
        return cat("\n#ifdef _WIN32\n__declspec(dllexport)\n"
                   "#elif defined(__GNUC__)\n__attribute__((used))\n#endif\n"
                   "const char k_cordis_build_graph[] = ", EscapeCString(document), ";\n");
    }

    ExtensionDiagnosticResult Inspect(const string &root,
                                      span<const ExtensionSourceFile> sources,
                                      span<const Diagnostic> diags) const override {
        ExtensionDiagnosticResult out;
        if (!provider) return out;
        try {
            out.additions = CordisDiagnostics::Inspect(*provider, root, sources, diags);
            if (auto &g = diagnostics.ActiveGraph()) g->VerifyInputs();
            out.source = cat("cordis/", provider->id);
            return out;
        } catch (const cordis::GraphError &e) {
            throw ToExtensionError(e);
        }
    }
};

class CordisLspSession final : public LspExtensionSession {
    CordisDiagnostics diagnostics;

public:
    CordisLspSession(const string &manifest, const string &exe) {
        try {
            diagnostics = CordisDiagnostics::Load(manifest, exe);
        } catch (const cordis::GraphError &e) {
            throw ToExtensionError(e);
        }
    }

    bool Enabled() const override { return diagnostics.Enabled(); }

    void WriteExperimentalCapabilities(JsonOut &j) const override {
        j.Member("klangCordisDiagnostics", 1);
        j.Member("klangCordisGraph", 1);
    }

    PinnedInspector PinInspector() const override {
        auto pinned = diagnostics.Pin();
        if (!pinned) return {};
        return [pinned](const string &root, span<const ExtensionSourceFile> sources,
                        span<const Diagnostic> diags) -> ExtensionDiagnosticResult {
            ExtensionDiagnosticResult out;
            out.additions = CordisDiagnostics::Inspect(*pinned, root, sources, diags);
            out.source = cat("cordis/", pinned->id);
            return out;
        };
    }

    bool HandleRequest(const string &method, const Json &params,
                       bool &dirty_all, optional<string> &result_json,
                       int &error_code, string &error_message,
                       string &error_data) override {
        if (method == "klang/cordis/selectDiagnostics") {
            auto id = params.Str("provider");
            if (id.empty()) {
                error_code = -32602;
                error_message = "expected a Cordis diagnostics provider identifier";
                return true;
            }
            try {
                if (diagnostics.Select(id)) dirty_all = true;
            } catch (const cordis::GraphError &e) {
                error_code = -32000;
                error_message = e.msg;
                error_data = e.Data();
                return true;
            }
            JsonOut j;
            j.BeginObject();
            j.Member("provider", diagnostics.ActiveId());
            j.EndObject();
            result_json = std::move(j.s);
            return true;
        }
        if (method == "klang/cordis/graph") {
            if (auto &graph = diagnostics.ActiveGraph()) result_json = graph->Document();
            return true;
        }
        return false;
    }

    void Reset() override { diagnostics.Reset(); }
};

class CordisCompilerExtension final : public CompilerExtension {
public:
    void AppendModuleDirs(const string &exe, vector<string> &dirs) const override {
        auto exedir = DirOf(exe);
        dirs.push_back(cat(exedir, "extensions/cordis/pkg/"));
        dirs.push_back(cat(exedir, "../extensions/cordis/pkg/"));
        dirs.push_back(cat(exedir, "../../extensions/cordis/pkg/"));
        dirs.push_back(cat(exedir, "../../../extensions/cordis/pkg/"));
        #ifdef K_CORDIS_PKG_PATH
            if (*K_CORDIS_PKG_PATH) dirs.push_back(cat(K_CORDIS_PKG_PATH, "/"));
        #endif
        dirs.push_back("extensions/cordis/pkg/");
    }

    vector<string> CliVerbs() const override { return { "cordis" }; }

    string CliOverviewLines() const override {
        return "  cordis     Resolve a provider graph as a lock document.\n";
    }

    string CliHelpTopic(const string &topic) const override {
        if (topic != "cordis") return {};
        return
R"(usage: k cordis resolve service --manifest file [--provider id]

Prints the content-addressed provider graph as JSON. It reads local files
and resolves the selected service without loading provider code.

Options:
  --manifest file       Read the Cordis provider catalog.
  --provider id         Override the root service's selection.
)";
    }

    int RunCliVerb(const string &verb, int argc, char **argv, const string &exe) const override {
        if (verb != "cordis") return 1;
        return cordis::RunResolveCli(argc - 2, argv + 2, false, CliHelpTopic(verb),
            [&](const string &manifest, const optional<string> &) {
                return CordisDiagnostics::ReadCatalog(manifest, exe);
            });
    }

    string CompileHelpOptions() const override {
        return
R"(  --cordis-manifest file
                        Select trusted diagnostics providers for this invocation.
  --cordis-lock file    Verify the provider graph before activating it. Generate
                        the lock with k lsp --cordis-manifest file --cordis-graph.
                        Supply both options together.
)";
    }

    bool ParseCompileOption(int &i, int argc, char **argv,
                            vector<pair<string, string>> &opts) const override {
        string_view arg = argv[i];
        if ((arg == "--cordis-manifest" || arg == "--cordis-lock") && i + 1 < argc) {
            opts.emplace_back(string(arg), string(argv[++i]));
            return true;
        }
        return false;
    }

    unique_ptr<CompilerSession> CreateCompileSession(
        const string &verb, bool has_shader, const string &exe,
        const vector<pair<string, string>> &opts, string &usage_error) const override {
        optional<string> manifest, lock;
        for (auto &[k, v] : opts) {
            if (k == "--cordis-manifest") manifest = v;
            else if (k == "--cordis-lock") lock = v;
        }
        if (!manifest.has_value() && !lock.has_value()) return nullptr;
        if ((verb != "check" && verb != "build") || has_shader ||
            !manifest || manifest->empty() || !lock || lock->empty()) {
            usage_error = "k check and k build require --cordis-manifest and --cordis-lock together";
            return nullptr;
        }
        return make_unique<CordisCompileSession>(*manifest, exe, *lock);
    }

    string LspHelpUsage() const override {
        return " [--cordis-manifest file]\n       k lsp --cordis-manifest file --cordis-graph";
    }

    string LspHelpOptions() const override {
        return
R"(  --cordis-manifest file
                        Select trusted native diagnostics providers for this server.
  --cordis-graph        Print the resolved graph or error as JSON without activation.
)";
    }

    bool ParseLspOption(size_t &i, const vector<string> &args,
                        vector<pair<string, string>> &opts) const override {
        if (args[i] == "--cordis-manifest" && i + 1 < args.size() && !args[i + 1].empty()) {
            opts.emplace_back("--cordis-manifest", args[++i]);
            return true;
        }
        if (args[i] == "--cordis-graph") {
            opts.emplace_back("--cordis-graph", "1");
            return true;
        }
        return false;
    }

    optional<int> RunLspAction(const string &exe,
                               const vector<pair<string, string>> &opts) const override {
        string manifest;
        bool print_graph = false;
        for (auto &[k, v] : opts) {
            if (k == "--cordis-manifest") manifest = v;
            else if (k == "--cordis-graph") print_graph = true;
        }
        if (!print_graph) return nullopt;
        try {
            auto catalog = manifest.empty() ? cordis::Catalog() : CordisDiagnostics::ReadCatalog(manifest, exe);
            puts(catalog.Resolve("diagnostics").Document().c_str());
            return 0;
        } catch (const cordis::GraphError &e) {
            puts(cat("{\"error\":", e.Data(), "}").c_str());
            return 1;
        }
    }

    unique_ptr<LspExtensionSession> CreateLspSession(
        const string &exe, const vector<pair<string, string>> &opts) const override {
        string manifest;
        for (auto &[k, v] : opts)
            if (k == "--cordis-manifest") manifest = v;
        if (manifest.empty()) return nullptr;
        return make_unique<CordisLspSession>(manifest, exe);
    }
};

static CordisCompilerExtension *g_ext = nullptr;
static unique_ptr<LspExtensionSession> g_lsp_session;
static unique_ptr<CompilerSession> g_compile_session;

static void AllocReply(string_view s, char **out, size_t *len_out) {
    if (!out || !len_out) return;
    char *buf = (char *)malloc(s.size() + 1);
    if (!buf) {
        *out = nullptr;
        *len_out = 0;
        return;
    }
    if (!s.empty()) memcpy(buf, s.data(), s.size());
    buf[s.size()] = '\0';
    *out = buf;
    *len_out = s.size();
}

static string_view NextNul(string_view s, size_t &pos) {
    if (pos >= s.size()) return {};
    auto nul = s.find('\0', pos);
    if (nul == string_view::npos) {
        auto r = s.substr(pos);
        pos = s.size();
        return r;
    }
    auto r = s.substr(pos, nul - pos);
    pos = nul + 1;
    return r;
}

static int64_t NextI64(string_view s, size_t &pos) {
    auto tok = NextNul(s, pos);
    if (tok.empty()) return 0;
    bool neg = false;
    size_t i = 0;
    if (tok[0] == '-') { neg = true; i = 1; }
    int64_t v = 0;
    for (; i < tok.size(); ++i) {
        if (tok[i] < '0' || tok[i] > '9') break;
        v = v * 10 + (tok[i] - '0');
    }
    return neg ? -v : v;
}

static string_view NextBytes(string_view s, size_t &pos) {
    int64_t n = NextI64(s, pos);
    if (n <= 0 || pos + (size_t)n > s.size()) return {};
    auto r = s.substr(pos, (size_t)n);
    pos += (size_t)n;
    return r;
}

static vector<pair<string, string>> ParseNulPairs(string_view b) {
    vector<pair<string, string>> opts;
    size_t pos = 0;
    while (pos < b.size()) {
        auto k = NextNul(b, pos);
        if (k.empty() && pos >= b.size()) break;
        auto v = NextNul(b, pos);
        opts.emplace_back(string(k), string(v));
    }
    return opts;
}

static void UnpackSnapshot(string_view b,
                           vector<ExtensionSourceFile> &sources,
                           vector<Diagnostic> &diags) {
    size_t pos = 0;
    int64_t nf = NextI64(b, pos);
    if (nf > 0) sources.reserve((size_t)nf);
    for (int64_t i = 0; i < nf; ++i) {
        auto p = NextBytes(b, pos);
        auto t = NextBytes(b, pos);
        sources.push_back({ p, t });
    }
    int64_t nd = NextI64(b, pos);
    if (nd > 0) diags.reserve((size_t)nd);
    for (int64_t i = 0; i < nd; ++i) {
        Diagnostic d;
        d.warning = NextI64(b, pos) != 0;
        d.where.fileidx = (int)NextI64(b, pos);
        d.where.line = (int)NextI64(b, pos);
        d.where.col = (int)NextI64(b, pos);
        d.where.endline = (int)NextI64(b, pos);
        d.where.endcol = (int)NextI64(b, pos);
        d.message = string(NextBytes(b, pos));
        diags.push_back(std::move(d));
    }
}

static string PackInspectResult(const ExtensionDiagnosticResult &res) {
    string out;
    out += res.source;
    out.push_back('\0');
    out += to_string(res.additions.size());
    out.push_back('\0');
    for (auto &d : res.additions) {
        out.push_back(d.warning ? '1' : '0');
        out.push_back('\0');
        out += to_string(d.where.fileidx); out.push_back('\0');
        out += to_string(d.where.line); out.push_back('\0');
        out += to_string(d.where.col); out.push_back('\0');
        out += to_string(d.where.endline); out.push_back('\0');
        out += to_string(d.where.endcol); out.push_back('\0');
        out += d.message; out.push_back('\0');
    }
    return out;
}

static string PackExtError(const CompilerExtensionError &e) {
    string out;
    out += e.source; out.push_back('\0');
    out += e.detail_key; out.push_back('\0');
    out += e.detail_json; out.push_back('\0');
    out += e.msg; out.push_back('\0');
    return out;
}

static int64_t CordisHostExtDispatch(void *, int64_t op,
                                     const char *a_ptr, size_t a_len,
                                     const char *b_ptr, size_t b_len,
                                     char **reply_out, size_t *reply_len_out) {
    if (!g_ext) return 0;
    string_view a(a_ptr ? a_ptr : "", a_len);
    string_view b(b_ptr ? b_ptr : "", b_len);

    switch (op) {
    case 0: {
        if (!g_lsp_session || !g_lsp_session->Enabled()) return 0;
        JsonOut j;
        j.BeginObject();
        g_lsp_session->WriteExperimentalCapabilities(j);
        j.EndObject();
        AllocReply(j.s, reply_out, reply_len_out);
        return 1;
    }
    case 1: {
        if (!g_lsp_session) return 0;
        static const Json kEmptyJson;
        Json root;
        try { root = ParseJson(string(b)); } catch (...) {}
        const Json *p = root.Get("params");
        const Json &params = p ? *p : kEmptyJson;
        bool dirty_all = false;
        optional<string> result_json;
        int error_code = 0;
        string error_message, error_data;
        if (!g_lsp_session->HandleRequest(string(a), params, dirty_all, result_json,
                                          error_code, error_message, error_data)) {
            return 0;
        }
        int64_t flag = dirty_all ? 4 : 0;
        if (error_code != 0) {
            string rep = to_string(error_code < 0 ? -error_code : error_code);
            rep.push_back('\0');
            rep += error_message;
            rep.push_back('\0');
            rep += error_data;
            AllocReply(rep, reply_out, reply_len_out);
            return flag | 2;
        }
        if (result_json.has_value()) {
            AllocReply(*result_json, reply_out, reply_len_out);
            return flag | 1;
        }
        return flag | 3;
    }
    case 2: {
        if (!g_lsp_session) return 0;
        auto insp = g_lsp_session->PinInspector();
        if (!insp) return 0;
        vector<ExtensionSourceFile> sources;
        vector<Diagnostic> diags;
        UnpackSnapshot(b, sources, diags);
        auto res = insp(string(a), sources, diags);
        AllocReply(PackInspectResult(res), reply_out, reply_len_out);
        return 1;
    }
    case 3: {
        g_lsp_session.reset();
        auto opts = ParseNulPairs(b);
        try {
            g_lsp_session = g_ext->CreateLspSession(string(a), opts);
        } catch (const CompilerExtensionError &e) {
            AllocReply(e.msg, reply_out, reply_len_out);
            return -2;
        } catch (const CompileError &e) {
            AllocReply(e.msg, reply_out, reply_len_out);
            return -2;
        }
        return g_lsp_session ? 1 : 0;
    }
    case 4: {
        auto opts = ParseNulPairs(b);
        auto res = g_ext->RunLspAction(string(a), opts);
        if (!res.has_value()) return 0;
        fflush(stdout);
        fflush(stderr);
        return 100 + *res;
    }
    case 5: {
        g_lsp_session.reset();
        return 1;
    }
    case 6: {
        return (g_lsp_session && (bool)g_lsp_session->PinInspector()) ? 1 : 0;
    }
    case 10: {
        vector<string> dirs;
        g_ext->AppendModuleDirs(string(a), dirs);
        string out;
        for (auto &d : dirs) { out += d; out.push_back('\0'); }
        if (out.empty()) return 0;
        AllocReply(out, reply_out, reply_len_out);
        return 1;
    }
    case 11: {
        string out;
        if (a == "verbs_nul") {
            for (auto &v : g_ext->CliVerbs()) { out += v; out.push_back('\0'); }
        } else if (a == "verbs_nl") {
            for (auto &v : g_ext->CliVerbs()) { out += v; out.push_back('\n'); }
        } else if (a == "overview") {
            out = g_ext->CliOverviewLines();
        } else if (a == "help_kv") {
            for (auto &v : g_ext->CliVerbs()) {
                out += v; out.push_back('\0');
                out += g_ext->CliHelpTopic(v); out.push_back('\0');
            }
        } else if (a == "compile_opts") {
            out = g_ext->CompileHelpOptions();
        } else if (a == "lsp_usage") {
            out = g_ext->LspHelpUsage();
        } else if (a == "lsp_opts") {
            out = g_ext->LspHelpOptions();
        } else if (a == "profile") {
            out = "with cordis";
        }
        if (out.empty()) return 0;
        AllocReply(out, reply_out, reply_len_out);
        return 1;
    }
    case 12: {
        size_t pos = 0;
        string verb(NextNul(a, pos));
        string exe(NextNul(a, pos));
        vector<string> storage;
        storage.push_back(exe);
        storage.push_back(verb);
        size_t bp = 0;
        while (bp < b.size()) {
            auto arg = NextNul(b, bp);
            storage.emplace_back(arg);
        }
        vector<char *> argv;
        argv.reserve(storage.size());
        for (auto &s : storage) argv.push_back(s.data());
        int rc = g_ext->RunCliVerb(verb, (int)argv.size(), argv.data(), exe);
        fflush(stdout);
        fflush(stderr);
        return 100 + rc;
    }
    case 13: {
        g_compile_session.reset();
        size_t pos = 0;
        string verb(NextNul(a, pos));
        bool has_shader = NextI64(a, pos) != 0;
        string exe(NextNul(a, pos));
        auto opts = ParseNulPairs(b);
        string usage_error;
        try {
            g_compile_session = g_ext->CreateCompileSession(verb, has_shader, exe, opts, usage_error);
        } catch (const CompilerExtensionError &e) {
            AllocReply(PackExtError(e), reply_out, reply_len_out);
            return -2;
        } catch (const CompileError &e) {
            CompilerExtensionError ce;
            ce.msg = e.msg;
            AllocReply(PackExtError(ce), reply_out, reply_len_out);
            return -2;
        }
        if (!usage_error.empty()) {
            AllocReply(usage_error, reply_out, reply_len_out);
            return -1;
        }
        if (!g_compile_session) return 0;
        string rep;
        rep.push_back(g_compile_session->HasInspector() ? '1' : '0');
        rep.push_back('\0');
        rep += g_compile_session->CacheIdentity();
        rep.push_back('\0');
        rep += g_compile_session->ExtraCDeclarations();
        AllocReply(rep, reply_out, reply_len_out);
        return 1;
    }
    case 14: {
        if (!g_compile_session || !g_compile_session->HasInspector()) return 0;
        vector<ExtensionSourceFile> sources;
        vector<Diagnostic> diags;
        UnpackSnapshot(b, sources, diags);
        try {
            auto res = g_compile_session->Inspect(string(a), sources, diags);
            AllocReply(PackInspectResult(res), reply_out, reply_len_out);
            return 1;
        } catch (const CompilerExtensionError &e) {
            AllocReply(PackExtError(e), reply_out, reply_len_out);
            return -2;
        } catch (const CompileError &e) {
            CompilerExtensionError ce;
            ce.msg = e.msg;
            AllocReply(PackExtError(ce), reply_out, reply_len_out);
            return -2;
        }
    }
    case 15: {
        g_compile_session.reset();
        return 1;
    }
    case 16: {
        size_t pos = 0;
        auto mode = NextNul(a, pos);
        bool has_next = NextI64(a, pos) != 0;
        size_t bp = 0;
        string arg0(NextNul(b, bp));
        string arg1 = has_next ? string(NextNul(b, bp)) : string();
        vector<pair<string, string>> opts;
        if (mode == "compile") {
            vector<string> s;
            s.push_back(arg0);
            if (has_next) s.push_back(arg1);
            vector<char *> av;
            for (auto &x : s) av.push_back(x.data());
            int idx = 0;
            if (!g_ext->ParseCompileOption(idx, (int)av.size(), av.data(), opts)) return 0;
            string rep;
            for (auto &[k, v] : opts) { rep += k; rep.push_back('\0'); rep += v; rep.push_back('\0'); }
            AllocReply(rep, reply_out, reply_len_out);
            return (int64_t)idx + 1;
        }
        if (mode == "lsp") {
            vector<string> s;
            s.push_back(arg0);
            if (has_next) s.push_back(arg1);
            size_t idx = 0;
            if (!g_ext->ParseLspOption(idx, s, opts)) return 0;
            string rep;
            for (auto &[k, v] : opts) { rep += k; rep.push_back('\0'); rep += v; rep.push_back('\0'); }
            AllocReply(rep, reply_out, reply_len_out);
            return (int64_t)idx + 1;
        }
        return 0;
    }
    default:
        return 0;
    }
}

struct CordisAutoRegister {
    CordisCompilerExtension ext;
    CordisAutoRegister() {
        g_ext = &ext;
        RegisterCompilerExtension(&ext);
        k_host_set_lsp_ext_callback(&CordisHostExtDispatch, nullptr);
    }
};

static CordisAutoRegister g_cordis_auto_register;

}  // namespace

LspExtensionSession *ActiveLspSession() { return g_lsp_session.get(); }
void SetActiveLspSession(unique_ptr<LspExtensionSession> sess) { g_lsp_session = std::move(sess); }

}  // namespace klang::cordis_ext
