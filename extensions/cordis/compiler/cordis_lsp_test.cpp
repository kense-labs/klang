// Deterministic Cordis LSP diagnostics lifecycle test (moved out of core test/lsp_server.c).
// Exercises the Cordis extension strictly through the pure-K LSP C ABI + LspExtensionSession.
#include "includes.h"
#include "utils.h"
#include "paths.h"
#include "json.h"
#include "compiler_extension.h"
#include "k_host.h"
#include "k_selfhost.h"

namespace klang::cordis_ext {
LspExtensionSession *ActiveLspSession();
void SetActiveLspSession(unique_ptr<LspExtensionSession> sess);
}  // namespace klang::cordis_ext

using namespace klang;

namespace {

static sl_u8 ToSl(string_view s) {
    return sl_u8 { reinterpret_cast<uint8_t *>(const_cast<char *>(s.data())),
                   static_cast<k_i64>(s.size()) };
}

static void Require(bool ok, const string &message) {
    if (!ok) throw runtime_error(message);
}

static string UriOfPath(const string &path) {
    string out = "file://";
    if (!path.empty() && path[0] != '/') out.push_back('/');
    for (unsigned char c : path) {
        if ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') ||
            c == '/' || c == '-' || c == '_' || c == '.' || c == '~' || c == ':') {
            out.push_back((char)c);
        } else {
            char hex[4];
            snprintf(hex, sizeof hex, "%%%02X", c);
            out += hex;
        }
    }
    return out;
}

struct LspHarness {
    int next_id = 1;
    map<string, vector<Json>> published;

    void Drain() {
        k_host_clear_out();
        klang_sh_lsp_test_take_sent();
        const char *buf = nullptr;
        size_t len = 0;
        k_host_get_out(&buf, &len);
        size_t pos = 0;
        while (pos < len) {
            const char *nul = static_cast<const char *>(memchr(buf + pos, '\0', len - pos));
            if (!nul) break;
            string body(buf + pos, (size_t)(nul - (buf + pos)));
            pos = (size_t)(nul - buf) + 1;
            if (body.find("publishDiagnostics") != string::npos) {
                auto msg = ParseJson(body);
                if (msg.Str("method") == "textDocument/publishDiagnostics") {
                    if (auto *params = msg.Get("params")) {
                        published[params->Str("uri")] = params->Arr("diagnostics");
                    }
                }
            }
        }
    }

    void Handle(const string &method, const string &params, bool request = true) {
        string msg = "{\"jsonrpc\":\"2.0\"";
        if (request) msg += cat(",\"id\":", next_id++);
        msg += cat(",\"method\":\"", method, "\",\"params\":", params, "}");
        Require(klang_sh_lsp_handle(ToSl(msg), 0) != 0, "server stopped at " + method);
        Drain();
    }

    void Settle() {
        while (klang_sh_lsp_analyze_due() != 0) {}
        Drain();
    }

    bool HasDiag(const string &uri, const string &source, const string &needle) const {
        auto it = published.find(uri);
        if (it == published.end()) return false;
        for (auto &d : it->second) {
            if (d.Str("source") == source && d.Str("message").find(needle) != string::npos)
                return true;
        }
        return false;
    }
};

static string DocumentParams(const string &uri, const string &text) {
    JsonOut j;
    j.BeginObject();
    j.Key("textDocument");
    j.BeginObject();
    j.Member("uri", uri);
    j.Member("version", 1);
    j.Member("languageId", "klang");
    j.Member("text", text);
    j.EndObject();
    j.EndObject();
    return j.s;
}

static unique_ptr<LspExtensionSession> LoadCordisLspSession(const string &exe, const string &manifest) {
    vector<pair<string, string>> opts = { { "--cordis-manifest", manifest } };
    for (auto *ext : RegisteredCompilerExtensions()) {
        if (auto sess = ext->CreateLspSession(exe, opts)) return sess;
    }
    throw runtime_error("Cordis compiler extension is not registered");
}

struct TestCtx {
    int argc;
    char **argv;
};

static int RunWorker(void *vp) {
    auto *ctx = static_cast<TestCtx *>(vp);
    int argc = ctx->argc;
    char **argv = ctx->argv;
    k_init(0, nullptr);
    int rc = 0;
    try {
        Require(argc == 7, "usage: k_cordis_lsp_test STDLIB WORKDIR LIB_A LIB_B LIB_FAILED LIB_INCOMPATIBLE");
        auto log = getenv("K_CORDIS_TEST_LOG");
        Require(log && *log, "missing Cordis fixture log path");
        filesystem::remove(log);
        auto events = [&]() {
            string text;
            Require(LoadFile(log, text), "missing Cordis fixture log");
            return text;
        };
        auto manifest = cat(argv[2], "/cordis-test.json");
        JsonOut config;
        config.BeginObject();
        config.Member("version", 1);
        config.Member("diagnostics", "a");
        config.Key("providers");
        config.BeginObject();
        const char *ids[] = { "a", "b", "failed", "incompatible" };
        for (int i = 0; i < 4; ++i) config.Member(ids[i], argv[3 + i]);
        config.Member("missing", "./cordis-test-no-library");
        config.EndObject();
        config.EndObject();
        auto f = fopen(manifest.c_str(), "wb");
        Require(f != nullptr, "cannot write Cordis fixture manifest");
        auto wrote = fwrite(config.s.data(), 1, config.s.size(), f);
        Require(fclose(f) == 0 && wrote == config.s.size(), "cannot finish Cordis fixture manifest");

        auto exe = filesystem::absolute(argv[0]).lexically_normal().string();
        klang_sh_lsp_test_init(ToSl(exe), ToSl(argv[1]), ToSl("test-rt"));
        cordis_ext::SetActiveLspSession(LoadCordisLspSession(exe, manifest));
        LspHarness h;
        h.Handle("initialize", "{\"capabilities\":{}}");
        auto program = cat(argv[2], "/cordis-test.k");
        string prog_text = "fn main() { print(missing_value); }\n";
        auto uri = UriOfPath(filesystem::weakly_canonical(program).generic_string());
        h.Handle("textDocument/didOpen", DocumentParams(uri, prog_text), false);
        h.Settle();

        auto has = [&](const string &id, const string &message) {
            return h.HasDiag(uri, id, message);
        };
        Require(has("cordis/a", "diagnostics from a") &&
                has("cordis/a", "observed compiler diagnostic") && has("klang", "missing_value"),
                "provider A did not receive the compiler diagnostics");

        auto select = [&](const string &id) {
            JsonOut params;
            params.BeginObject();
            params.Member("provider", id);
            params.EndObject();
            h.Handle("klang/cordis/selectDiagnostics", params.s);
        };

        auto in_flight = cordis_ext::ActiveLspSession()->PinInspector();
        Require((bool)in_flight, "provider A was not pinned");
        select("b");
        Require(klang_sh_lsp_next_due_ms() >= 0 && events() == "start a\nstart b\n",
                "replacement retired a pinned provider");
        vector<ExtensionSourceFile> sources = { { program, prog_text } };
        Diagnostic sample_diag;
        sample_diag.warning = false;
        sample_diag.where = { 0, 1, 19, 0, 0 };
        sample_diag.message = "undeclared identifier: missing_value";
        vector<Diagnostic> diags = { sample_diag };
        auto from_a = in_flight(program, sources, diags);
        Require(!from_a.additions.empty() && from_a.additions[0].message == "diagnostics from a",
                "a pinned request could not call the old provider after replacement");
        h.Settle();
        Require(has("cordis/b", "diagnostics from b") && !has("cordis/a", "diagnostics from a"),
                "the next analysis did not use the replacement");
        in_flight = {};
        Require(events() == "start a\nstart b\nstop a\n",
                "the retired provider was not stopped after its last request");

        for (auto id : { "failed", "incompatible", "missing", "/not/an/allowed/provider" }) {
            select(id);
            Require(klang_sh_lsp_next_due_ms() < 0 && has("cordis/b", "diagnostics from b"),
                    cat("selection did not roll back for ", id));
        }
        Require(events() == "start a\nstart b\nstop a\nstart failed\nstop failed\n",
                "staged provider cleanup or ABI validation is wrong");
        select("builtin");
        h.Settle();
        Require(!has("cordis/b", "diagnostics from b") && has("klang", "missing_value"),
                "switch to the built-in provider did not clear supplemental diagnostics");
        Require(events() == "start a\nstart b\nstop a\nstart failed\nstop failed\nstop b\n",
                "provider B was not stopped once");

        // Cover HandleRequest edge cases: same-provider no-op, empty provider -32602, graph query, unknown method, Reset, and bad manifest
        select("builtin");
        h.Handle("klang/cordis/selectDiagnostics", "{\"provider\":\"\"}");
        h.Handle("klang/cordis/graph", "{}");
        {
            bool dirty = false;
            optional<string> res;
            int code = 0;
            string msg, data;
            Require(!cordis_ext::ActiveLspSession()->HandleRequest("klang/cordis/unknown", ParseJson("{}"),
                                                                  dirty, res, code, msg, data),
                    "unknown cordis method should return false");
            cordis_ext::ActiveLspSession()->Reset();
        }
        cordis_ext::SetActiveLspSession({});
        {
            bool threw = false;
            try {
                LoadCordisLspSession(exe, cat(argv[2], "/no-such-cordis-manifest.json"));
            } catch (const CompilerExtensionError &) {
                threw = true;
            }
            Require(threw, "missing manifest should throw CompilerExtensionError");
        }
        {
            // Unsupported multi-service diagnostics graph
            auto m2 = cat(argv[2], "/cordis-multi.json");
            JsonOut j2;
            j2.BeginObject();
            j2.Member("version", 2);
            j2.Key("selections"); j2.BeginObject(); j2.Member("diagnostics", "a"); j2.EndObject();
            j2.Key("providers"); j2.BeginObject();
            j2.Key("a"); j2.BeginObject();
            j2.Member("service", "diagnostics"); j2.Member("version", 1); j2.Member("library", argv[3]);
            j2.Key("requires"); j2.BeginObject();
            j2.Key("helper"); j2.BeginObject(); j2.Member("minVersion", 1); j2.Member("maxVersion", 1); j2.EndObject();
            j2.EndObject(); j2.EndObject();
            j2.Key("h"); j2.BeginObject();
            j2.Member("service", "helper"); j2.Member("version", 1); j2.Member("library", argv[4]);
            j2.EndObject();
            j2.EndObject(); j2.EndObject();
            auto f2 = fopen(m2.c_str(), "wb");
            Require(f2 != nullptr && fwrite(j2.s.data(), 1, j2.s.size(), f2) == j2.s.size() && fclose(f2) == 0,
                    "write multi manifest");
            bool threw = false;
            try {
                LoadCordisLspSession(exe, m2);
            } catch (const CompilerExtensionError &e) {
                threw = e.detail_json.find("unsupported_service") != string::npos;
            }
            Require(threw, "multi-service diagnostics manifest should reject unsupported_service");
            filesystem::remove(m2);
        }
    } catch (const CompileError &e) {
        fprintf(stderr, "cordis lsp test failed: %s\n", e.msg.c_str());
        rc = 1;
    } catch (const exception &e) {
        fprintf(stderr, "cordis lsp test failed: %s\n", e.what());
        rc = 1;
    }
    cordis_ext::SetActiveLspSession({});
    k_exit();
    return rc;
}

}  // namespace

int main(int argc, char **argv) {
    k_host_set_argv0(argc > 0 && argv[0] ? argv[0] : "k_cordis_lsp_test");
    TestCtx ctx { argc, argv };
    return k_host_run_on_compiler_stack(RunWorker, &ctx);
}
