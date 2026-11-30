// Deterministic Cordis LSP diagnostics lifecycle test (moved out of core test/lsp_server.cpp).
// Exercises the Cordis extension strictly through the core Server + LspExtensionSession interface.
#define main k_original_main
#include "main.cpp"
#undef main

using namespace klang;

static void Require(bool ok, const string &message) {
    if (!ok) throw runtime_error(message);
}

static void Handle(Server &server, const string &method, const string &params, bool request = true) {
    Message m;
    m.method = method;
    m.id = request ? "1" : "";
    m.json = ParseJson("{\"params\":" + params + "}");
    Require(server.Handle(m), "server stopped at " + method);
}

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

static bool Published(const Root &root, const string &uri, const string &source, const string &message) {
    auto found = root.published.find(uri);
    if (found == root.published.end()) return false;
    for (auto &item : found->second) {
        auto json = ParseJson(item.json);
        if (json.Str("source") == source && json.Str("message").find(message) != string::npos) return true;
    }
    return false;
}

static unique_ptr<LspExtensionSession> LoadCordisLspSession(const string &exe, const string &manifest) {
    vector<pair<string, string>> opts = { { "--cordis-manifest", manifest } };
    for (auto *ext : RegisteredCompilerExtensions()) {
        if (auto sess = ext->CreateLspSession(exe, opts)) return sess;
    }
    throw runtime_error("Cordis compiler extension is not registered");
}

int main(int argc, char **argv) {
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

        auto exe = ExePath(argv[0]);
        Server server(exe, argv[1]);
        server.ws.extension = LoadCordisLspSession(exe, manifest);
        Handle(server, "initialize", "{\"capabilities\":{}}");
        auto program = cat(argv[2], "/cordis-test.k");
        auto uri = UriOfPath(CanonicalPath(program));
        Handle(server, "textDocument/didOpen",
               DocumentParams(uri, "fn main() { print(missing_value); }\n"), false);
        server.ws.Settle();
        auto root = server.ws.FindRoot(PathKey(program));
        Require(root && root->analysis, "Cordis fixture was not analyzed");
        auto has = [&](const string &id, const string &message) {
            return Published(*root, uri, id, message);
        };
        Require(has("cordis/a", "diagnostics from a") &&
                has("cordis/a", "observed compiler diagnostic") && has("klang", "missing_value"),
                "provider A did not receive the compiler diagnostics");
        auto select = [&](const string &id) {
            JsonOut params;
            params.BeginObject();
            params.Member("provider", id);
            params.EndObject();
            Handle(server, "klang/cordis/selectDiagnostics", params.s);
        };
        auto in_flight = server.ws.extension->PinInspector();
        Require((bool)in_flight, "provider A was not pinned");
        select("b");
        Require(root->dirty && events() == "start a\nstart b\n", "replacement retired a pinned provider");
        auto &analysis = *root->analysis;
        vector<ExtensionSourceFile> sources;
        sources.reserve(analysis.ast->sources.size());
        for (auto &[path, contents] : analysis.ast->sources) sources.push_back({ path, *contents });
        auto from_a = in_flight(root->path, sources, analysis.diags);
        Require(!from_a.additions.empty() && from_a.additions[0].message == "diagnostics from a",
                "a pinned request could not call the old provider after replacement");
        server.ws.Settle();
        Require(has("cordis/b", "diagnostics from b") && !has("cordis/a", "diagnostics from a"),
                "the next analysis did not use the replacement");
        in_flight = {};
        Require(events() == "start a\nstart b\nstop a\n",
                "the retired provider was not stopped after its last request");

        for (auto id : { "failed", "incompatible", "missing", "/not/an/allowed/provider" }) {
            select(id);
            Require(!root->dirty && has("cordis/b", "diagnostics from b"),
                    cat("selection did not roll back for ", id));
        }
        Require(events() == "start a\nstart b\nstop a\nstart failed\nstop failed\n",
                "staged provider cleanup or ABI validation is wrong");
        select("builtin");
        server.ws.Settle();
        Require(!has("cordis/b", "diagnostics from b") && has("klang", "missing_value"),
                "switch to the built-in provider did not clear supplemental diagnostics");
        Require(events() == "start a\nstart b\nstop a\nstart failed\nstop failed\nstop b\n",
                "provider B was not stopped once");

        // Cover HandleRequest edge cases: same-provider no-op, empty provider -32602, graph query, unknown method, Reset, and bad manifest
        select("builtin");
        Handle(server, "klang/cordis/selectDiagnostics", "{\"provider\":\"\"}");
        Handle(server, "klang/cordis/graph", "{}");
        {
            bool dirty = false;
            optional<string> res;
            int code = 0;
            string msg, data;
            Require(!server.ws.extension->HandleRequest("klang/cordis/unknown", ParseJson("{}"),
                                                        dirty, res, code, msg, data),
                    "unknown cordis method should return false");
            server.ws.extension->Reset();
        }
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
        return 0;
    } catch (const CompileError &e) {
        fprintf(stderr, "cordis lsp test failed: %s\n", e.msg.c_str());
        return 1;
    } catch (const exception &e) {
        fprintf(stderr, "cordis lsp test failed: %s\n", e.what());
        return 1;
    }
}
