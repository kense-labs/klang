#!/bin/sh
set -eu
T="$DMOKA_DIR/skills/model-check-design/scripts"
B="$DMOKA_DIR/skills/bounded-model-check/scripts"
V=verification/kcl
"$T/setup.sh" --check
"$B/freeze-rule.sh" --check "$V/rules.md"
"$T/anchors.sh" "$V/Flow.tla" --repo .
for n in 2 3; do
    "$T/freeze.sh" check "$V/Flow.tla" --config "$V/Flow$n.cfg"
    "$T/model-check-design.sh" "$V/Flow.tla" --config "$V/Flow$n.cfg" --workers 1
done
while IFS="$(printf '\t')" read -r line old new inv; do
    echo "Control $line [$old] -> [$new] ($inv)"
    output=$("$T/able-to-fail.sh" "$V/Flow.tla" --config "$V/Flow2.cfg" --line "$line" --from "$old" --to "$new")
    echo "$output"
    echo "$output" | grep -q "Invariant $inv is violated"
done <"$V/controls.tsv"
"$T/escape-hatches.sh" 6f0953c
"$V/mutate.sh"
