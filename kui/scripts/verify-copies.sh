#!/usr/bin/env bash
# Check what a consumer actually receives. A shared app can hide missing imports.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CLI="$TMP/kui"
k build "$ROOT/tools/cli/main.k" -o "$CLI"
if (( $# )); then
    printf '%s\n' "$@" > "$TMP/items"
else
    "$CLI" list | awk -F '\t' 'NF >= 3 && $1 != "kui-foundation" { print $1 }' > "$TMP/items"
fi
test -s "$TMP/items"
verify_copy() {
    local name="$1" dest="$2" demo
    "$CLI" init --path "$dest" --registry "$ROOT/registry" || return 1
    "$CLI" add "$name" --path "$dest" || return 1
    "$CLI" doctor --path "$dest" || return 1
    case "$name" in
        button) demo='kui::button_demo(ui)' ;;
        app-shell) demo='kui::app_shell_demo(ui, false)' ;;
        app-shell-flat) demo='kui::app_shell_demo(ui, true)' ;;
        *) demo="kui_${name//-/_}::demo(ui)" ;;
    esac
    cat > "$dest/main.k" <<KAPP
import std;
import kgpui from "./vendor/kgpui";
import kgpui.browser;
import kui from "./ui";

fn main() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.begin_frame(894.0, 760.0);
    let root = $demo;
    kui_ui::finish_frame(ui,dl,root.idx);
    assert(kui_ui::kg_tree.nodes.len > 0);
}
KAPP
    k run "$dest/main.k"
}
count=0
failures=0
while IFS= read -r name; do
    count=$((count + 1))
    if verify_copy "$name" "$TMP/app" >"$TMP/log" 2>&1; then
        echo "ok $name"
    else
        echo "FAILED $name" >&2
        tail -20 "$TMP/log" >&2
        failures=$((failures + 1))
    fi
    rm -rf "$TMP/app"
done < "$TMP/items"
echo "Checked $count isolated component installs, $failures failed"
test "$failures" -eq 0
