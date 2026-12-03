// Standalone Cordis CLI (`k-cordis`): resolves a provider catalog into a
// content-addressed lock document without depending on the core K compiler.
#include "includes.h"
#include "utils.h"
#include "paths.h"
#include "resolve_cli.h"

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
    return cordis::RunResolveCli(argc - 1, argv + 1, true, USAGE,
        [&](const string &manifest, const optional<string> &artifact) {
            const cordis::LinkedProvider linked[] = {
                { "builtin", "diagnostics", 1, artifact ? *artifact : AbsolutePath(argv[0]) }
            };
            return cordis::Catalog::Load(manifest, linked);
        });
}
