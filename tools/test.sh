#!/bin/bash
# Usage from the checkout root: bash tools/test.sh ../rattle
set -euo pipefail
r=$(realpath "${1:-../rattle}")
root=$(pwd)
[[ $(git -C "$r" rev-parse HEAD) == 3237c1496bb7566637d2bacf51c67d8c984d4e56 ]] || { echo "Unexpected Rattle revision" >&2; exit 1; }
export ANTT="$r/antt/target/release/antt" ANTT_CACHE_DIR="$root/build/cache"
export JOBS=${JOBS:-3} JOB_MEMORY=${JOB_MEMORY:-3}
mkdir -p build
export WORK=$(mktemp -d "$root/build/steps.XXXXXX")
export SKIPPED="$WORK/empty" UNCOMPILED="$WORK/empty"
touch "$WORK/empty"
cat > "$WORK/crates" <<MANIFEST
core $root/bootstrap/core/lib.rt
rift $root/src/lib.rt core
app $root/tests/main.rt core rift
MANIFEST
"$r/rattle/reference/stage0/stage0.sh" --unproved "$WORK/crates" "$WORK/app"
for report in skipped uncompiled stubs; do
    [[ ! -s "$WORK/$report" ]] || { cat "$WORK/$report" >&2; exit 1; }
done
cp "$WORK/app" build/app
if [[ $(uname -m) == x86_64 ]]; then
    timeout 10 build/app
else
    runner=$(command -v qemu-x86_64-static || command -v qemu-x86_64)
    timeout 10 "$runner" -cpu max build/app
fi
echo 'PASS compiled Rattle tests'
