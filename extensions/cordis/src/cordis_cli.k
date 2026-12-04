// Pure-K standalone Cordis CLI (`k-cordis`): resolves a provider catalog into
// a content-addressed lock document with zero C++ dependencies.

import os;
import cordis_graph from "../pkg";

const USAGE: const u8[:] =
    "usage: k-cordis resolve <service> --manifest <file> [--provider <id>] [--builtin-artifact <path>]\n\nPrints the content-addressed Cordis provider graph as JSON. It reads local\nfiles and resolves the selected service without loading provider code.\n\nOptions:\n  --manifest file           Read the Cordis provider catalog.\n  --provider id             Override the root service's selection.\n  --builtin-artifact path   Executable path recorded for the linked `builtin`\n                            diagnostics provider (defaults to this binary).\n";

fn main() {
    let av = args();
    let exe = if av.len > 0 { av[0] } else { "k-cordis" };
    let rest = if av.len > 1 { av[1..av.len] } else { av[0..0] };
    let rc = cordis_graph::run_resolve_cli(rest, true, USAGE, exe);
    if rc != 0 { exit(rc as! i32); }
}
