// Generic compiler extension interface. The K language core has no dependency
// on any specific extension; an optional extension registers itself through
// this interface when linked into a host binary.
#pragma once

namespace klang {

struct ExtensionSourceFile {
    string_view path;
    string_view contents;
};

struct CompilerExtensionError : CompileError {
    string source;       // Diagnostic source label (e.g. an extension name).
    string detail_key;   // Optional JSON member key in `--diagnostics json`.
    string detail_json;  // Optional raw JSON payload for that member.
};

struct ExtensionDiagnosticResult {
    vector<Diagnostic> additions;
    string source;
};

struct CompilerSession {
    virtual ~CompilerSession() = default;
    virtual bool HasInspector() const = 0;
    virtual string_view CacheIdentity() const = 0;
    virtual string ExtraCDeclarations() const = 0;
    virtual ExtensionDiagnosticResult Inspect(const string &root,
                                              span<const ExtensionSourceFile> sources,
                                              span<const Diagnostic> diags) const = 0;
};

struct LspExtensionSession {
    virtual ~LspExtensionSession() = default;
    virtual bool Enabled() const = 0;
    virtual void WriteExperimentalCapabilities(JsonOut &j) const = 0;
    using PinnedInspector = function<ExtensionDiagnosticResult(
        const string &root, span<const ExtensionSourceFile> sources,
        span<const Diagnostic> diags)>;
    virtual PinnedInspector PinInspector() const = 0;
    virtual bool HandleRequest(const string &method, const Json &params,
                               bool &dirty_all, optional<string> &result_json,
                               int &error_code, string &error_message,
                               string &error_data) = 0;
    virtual void Reset() = 0;
};

struct CompilerExtension {
    virtual ~CompilerExtension() = default;

    // Optional extra module search directories (e.g. an extension's K package).
    virtual void AppendModuleDirs(const string &exe, vector<string> &dirs) const {
        (void)exe;
        (void)dirs;
    }

    // Optional top-level CLI subcommands.
    virtual vector<string> CliVerbs() const { return {}; }
    virtual string CliOverviewLines() const { return {}; }
    virtual string CliHelpTopic(const string &topic) const {
        (void)topic;
        return {};
    }
    virtual int RunCliVerb(const string &verb, int argc, char **argv, const string &exe) const {
        (void)verb;
        (void)argc;
        (void)argv;
        (void)exe;
        return 1;
    }

    // Optional `check` / `build` options and compile session.
    virtual string CompileHelpOptions() const { return {}; }
    virtual bool ParseCompileOption(int &i, int argc, char **argv,
                                    vector<pair<string, string>> &opts) const {
        (void)i;
        (void)argc;
        (void)argv;
        (void)opts;
        return false;
    }
    virtual unique_ptr<CompilerSession> CreateCompileSession(
        const string &verb, bool has_shader, const string &exe,
        const vector<pair<string, string>> &opts, string &usage_error) const {
        (void)verb;
        (void)has_shader;
        (void)exe;
        (void)opts;
        (void)usage_error;
        return nullptr;
    }

    // Optional `k lsp` options, pre-server actions, and server session.
    virtual string LspHelpUsage() const { return {}; }
    virtual string LspHelpOptions() const { return {}; }
    virtual bool ParseLspOption(size_t &i, const vector<string> &args,
                                vector<pair<string, string>> &opts) const {
        (void)i;
        (void)args;
        (void)opts;
        return false;
    }
    virtual optional<int> RunLspAction(const string &exe,
                                       const vector<pair<string, string>> &opts) const {
        (void)exe;
        (void)opts;
        return nullopt;
    }
    virtual unique_ptr<LspExtensionSession> CreateLspSession(
        const string &exe, const vector<pair<string, string>> &opts) const {
        (void)exe;
        (void)opts;
        return nullptr;
    }
};

// Active extension registry (empty in a pure language-core build).
inline vector<const CompilerExtension *> &RegisteredCompilerExtensions() {
    static vector<const CompilerExtension *> extensions;
    return extensions;
}

inline void RegisterCompilerExtension(const CompilerExtension *ext) {
    if (ext) RegisteredCompilerExtensions().push_back(ext);
}

}  // namespace klang
