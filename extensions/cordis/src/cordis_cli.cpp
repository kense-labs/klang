// Standalone Cordis CLI (`k-cordis`): resolves a provider catalog into a
// content-addressed lock document without depending on the core K compiler.
#include "includes.h"
#include "utils.h"
#include "paths.h"
#include "graph.h"

namespace {

using namespace klang;

constexpr const char *USAGE =
R"(usage: k-cordis resolve <service> --manifest <file> [--provider <id>] [--builtin-artifact <path>]

Prints the content-addressed Cordis provider graph as JSON. It reads local
files and resolves the selected service without loading provider code.

Options:
  --manifest file           Read the Cordis provider catalog.
  --provider id             Override the root service's selection.
  --builtin-artifact path   Executable path recorded for the linked `builtin`
                            diagnostics provider (defaults to this binary).
)";

}  // namespace

int main(int argc, char **argv) {
    for (int i = 1; i < argc; ++i) {
        string_view arg = argv[i];
        if (arg == "-h" || arg == "--help") {
            fputs(USAGE, stdout);
            return 0;
        }
    }
    if (argc < 4 || string_view(argv[1]) != "resolve" || !*argv[2]) {
        fputs(USAGE, stderr);
        return 1;
    }
    optional<string> manifest, provider, builtin_artifact;
    for (int i = 3; i < argc; ++i) {
        string_view arg = argv[i];
        if (arg == "--manifest" && !manifest && i + 1 < argc) manifest = argv[++i];
        else if (arg == "--provider" && !provider && i + 1 < argc) provider = argv[++i];
        else if (arg == "--builtin-artifact" && !builtin_artifact && i + 1 < argc) builtin_artifact = argv[++i];
        else {
            fprintf(stderr, "k-cordis: unexpected argument %s (see k-cordis --help)\n", argv[i]);
            return 1;
        }
    }
    if (!manifest || manifest->empty() || (provider && provider->empty()) ||
        (builtin_artifact && builtin_artifact->empty())) {
        fputs(USAGE, stderr);
        return 1;
    }
    try {
        string artifact = builtin_artifact ? *builtin_artifact : AbsolutePath(argv[0]);
        const cordis::LinkedProvider linked[] = { { "builtin", "diagnostics", 1, artifact } };
        auto catalog = cordis::Catalog::Load(*manifest, linked);
        auto document = catalog.Resolve(argv[2], provider).Document();
        puts(document.c_str());
        return 0;
    } catch (const cordis::GraphError &error) {
        printf("{\"error\":%s}\n", error.Data().c_str());
        return 1;
    } catch (const CompileError &error) {
        fprintf(stderr, "k-cordis: %s\n", error.msg.c_str());
        return 1;
    }
}
