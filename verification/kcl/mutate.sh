#!/bin/sh
set -eu
: "${DMOKA_DIR:?set DMOKA_DIR to the dmoka/skills checkout}"
P="$DMOKA_DIR/skills/property-testing/scripts"
V=verification/kcl
"$P/freeze.sh" src/k/project_properties.k | diff - "$V/properties.sha256"
root=$PWD
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git archive HEAD src/k | tar -x -C "$tmp"
cp src/k/project_properties.k "$tmp/src/k/"
cd "$tmp"
check() {
    "$root/build/k" run src/k/project_properties.k --stdlib "$root/stdlib"
}
check
while IFS="$(printf '\t')" read -r file line before after; do
    "$P/plant-mutant.sh" "src/k/$file.k" "$line" "$before" "$after" -- "$root/build/k" run src/k/project_properties.k --stdlib "$root/stdlib" >trial.log || { cat trial.log; exit 1; }
    grep -Ei 'assertion failed|assert failed|assertion failure' trial.log || { cat trial.log; exit 1; }
    grep 'KILLED' trial.log
done <"$root/$V/mutations.tsv"
check
