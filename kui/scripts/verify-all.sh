#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"

echo "==> 1. Running all KUI headless tests (engine, foundation, primitives, all 397x2 components)"
k test "$ROOT/tests/"

echo "==> 2. Building registry JSONs, catalog.json, md/*.md, llms.txt & verifying preview=source SHA-256"
BUILD_BIN="${TMPDIR:-/tmp}/kui-build-verify"
k build "$ROOT/tools/registry-build/main.k" -o "$BUILD_BIN"
"$BUILD_BIN" build --root "$ROOT"
"$BUILD_BIN" verify-preview --root "$ROOT"
rm -f "$BUILD_BIN"

echo "==> 3. Testing copy-source CLI (init, add, doctor, standalone compile on official kgpui)"
CLI_BIN="${TMPDIR:-/tmp}/kui-cli-verify"
k build "$ROOT/tools/cli/main.k" -o "$CLI_BIN"
TMP_APP="$(mktemp -d)"
"$CLI_BIN" init --path "$TMP_APP" --registry "$ROOT/registry"
"$CLI_BIN" add button switch tabs kanban --path "$TMP_APP"
"$CLI_BIN" doctor --path "$TMP_APP"
cat > "$TMP_APP/main.k" <<'KAPP'
import std;
import os;
import kgpui from "./vendor/kgpui";
import kgpui.browser;
import kui from "./ui";

fn main() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.begin_frame(640.0, 360.0, 1.0);
    let btn, _ = kui::button("ok").primary().label("Official KGPUI").render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().p(16.0).bg(kgpui::white()).child(btn);
    kui_ui::finish_frame(ui, dl, root.idx);
    assert(dl.ops.len > 0 && kui_ui::kg_tree.nodes.len >= 2);
    write_stdout("ok: standalone copy-source CLI app compiled & ran on official kgpui\n");
}
KAPP
k run "$TMP_APP/main.k"
rm -rf "$TMP_APP" "$CLI_BIN"

echo "==> 4. Verifying templates/app/main.k runs cleanly"
k run "$ROOT/templates/app/main.k"

echo "==> 5. Exporting web DrawList frames & building bilingual static site (pure K)"
"$ROOT/scripts/build-web.sh"
"$ROOT/scripts/build-site.sh"
CHECK_BIN="${TMPDIR:-/tmp}/kui-site-check-verify"
k build "$ROOT/tools/site-check/main.k" -o "$CHECK_BIN"
"$CHECK_BIN" "$ROOT/website/dist"
rm -f "$CHECK_BIN"

echo "==> ALL KUI VERIFICATION GATES PASSED!"
