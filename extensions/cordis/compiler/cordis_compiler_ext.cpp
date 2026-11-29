// Cordis compiler & LSP extension adapter.
// Linked into `k` ONLY when K_ENABLE_CORDIS=ON; the K language core interacts
// solely through the generic SPI in src/compiler_extension.h.
#include "includes.h"
#include "utils.h"
#include "paths.h"
#include "json.h"
#include "shared_library.h"
#include "compiler_extension.h"
#include "cordis_diagnostics.h"
#include "cordis_paths.h"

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
        switch (c) {
            case '\\': r += "\\\\"; break;
            case '"':  r += "\\\""; break;
            case '\n': r += "\\n"; break;
            case '\r': r += "\\r"; break;
            case '\t': r += "\\t"; break;
            default:
                if (c < 0x20 || c >= 0x7f) {
                    char buf[8];
                    snprintf(buf, sizeof(buf), "\\%03o", c);
                    r += buf;
                } else {
                    r += (char)c;
                }
                break;
        }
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
        if (argc < 4 || string_view(argv[2]) != "resolve" || !*argv[3]) {
            fputs(CliHelpTopic("cordis").c_str(), stderr);
            return 1;
        }
        optional<string> manifest, provider;
        for (int i = 4; i < argc; ++i) {
            string_view arg = argv[i];
            if (arg == "--manifest" && !manifest && i + 1 < argc) manifest = argv[++i];
            else if (arg == "--provider" && !provider && i + 1 < argc) provider = argv[++i];
            else {
                fprintf(stderr, "unexpected Cordis argument %s (see k help cordis)\n", argv[i]);
                return 1;
            }
        }
        if (!manifest || manifest->empty() || (provider && provider->empty())) {
            fputs(CliHelpTopic("cordis").c_str(), stderr);
            return 1;
        }
        try {
            auto catalog = CordisDiagnostics::ReadCatalog(*manifest, exe);
            auto document = catalog.Resolve(argv[3], provider).Document();
            puts(document.c_str());
            return 0;
        } catch (const cordis::GraphError &error) {
            printf("{\"error\":%s}\n", error.Data().c_str());
            return 1;
        }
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

struct CordisAutoRegister {
    CordisCompilerExtension ext;
    CordisAutoRegister() { RegisterCompilerExtension(&ext); }
};

static CordisAutoRegister g_cordis_auto_register;

}  // namespace
}  // namespace klang::cordis_ext
