#!/usr/bin/env bash
#
# Runs every case file under A2UI_CASES_DIR through `ui-measure assess` —
# one file per process (a crashing case cannot poison the rest) — collects
# (the run uses --tag headless: the MCP-style app renders without a window)
# the [UI-MEASURE] verdict lines into build/measure/verdicts.ndjson, then
# checks them against the committed baseline (compiler-test semantics:
# drift fails the run, --update blesses).
#
# Usage:
#   npm run measure                                        # default corpus + profiles/us.json
#   A2UI_CASES_DIR=../a2ui-browser/cases npm run measure    # explicit corpus
#   A2UI_PROFILE=profiles/jp.json npm run measure           # judge under another profile
#   A2UI_THEME=dark npm run measure                         # render the corpus dark
#   A2UI_MEASURE_UPDATE=1 npm run measure                   # (re)bless the baseline
#   A2UI_PARALLEL=4 npm run measure                         # parallelism (default 4)
set -u

PKG_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"   # arktsx/ui-measure
ARKTS="$PKG_DIR/../../node_modules/.bin/arkts"

if [ -z "${A2UI_CASES_DIR:-}" ]; then
  A2UI_CASES_DIR="$PKG_DIR/../a2ui-browser/cases"
fi
if [ ! -d "$A2UI_CASES_DIR" ]; then
  echo "[MEASURE] cases dir not found: $A2UI_CASES_DIR" >&2
  exit 2
fi
PROFILE="${A2UI_PROFILE:-profiles/us.json}"
THEME="${A2UI_THEME:-light}"
PAR="${A2UI_PARALLEL:-4}"
PROFILE_ID="$(basename "$PROFILE" .json)"
if [ "$PROFILE_ID" = "$PROFILE" ]; then
  echo "[MEASURE] profile must be a .json file: $PROFILE" >&2
  exit 2
fi

export LD_LIBRARY_PATH="$PKG_DIR/../.packages${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export HEADLESS=1
export PKG_DIR ARKTS A2UI_CASES_DIR

BUILD_DIR="$PKG_DIR/build/measure"
ART_DIR="$BUILD_DIR/artifacts/$PROFILE_ID-$THEME"
BASELINE="$PKG_DIR/baseline/$PROFILE_ID-$THEME.json"
mkdir -p "$BUILD_DIR" "$BUILD_DIR/logs" "$ART_DIR"
NDJSON="$BUILD_DIR/verdicts.ndjson"
: > "$NDJSON"

run_one() {
    local f="$1"
    (cd "$PKG_DIR" && CLI_ARGS="ui-measure assess --profile $PROFILE --case $f --out $ART_DIR --theme $THEME" \
        "$ARKTS" run lib/main.ets --no-build --tag headless 2>>"$BUILD_DIR/logs/$(basename "$f").log")
}

verdict_of() {
    # the flat case name carried by the machine line ("case":"01-buttons")
    grep '^\[UI-MEASURE\] {' | grep -o '"case":"[^"]*"' | head -1 | sed 's/"case":"//;s/"$//'
}

# Reject paths with whitespace: they would corrupt the space-delimited
# CLI_ARGS below (the corpus is [0-9a-z-].json, so this is defensive only).
mapfile -t FILES < <(find "$A2UI_CASES_DIR" -type f \( -name '*.json' -o -name '*.jsonl' -o -name '*.dat' \) | sort | grep -v '[[:space:]]')
echo "[MEASURE] files=${#FILES[@]} dir=$A2UI_CASES_DIR profile=$PROFILE_ID theme=$THEME parallel=$PAR" >&2

# Pass 1: parallel. Pass 2: serial retry for the cases it dropped — the shared
# runtime occasionally loses a process under load (observed with the sweep);
# a retry makes the corpus set deterministic without giving up the speed.
run_file() {
    local f="$1"
    local out
    out=$(run_one "$f")
    local verdict
    verdict="$(printf "%s\n" "$out" | verdict_of)"
    if [ -n "$verdict" ]; then
        printf "%s\n" "$out" | grep '^\[UI-MEASURE\] {' | sed 's/^\[UI-MEASURE\] //' >> "$NDJSON"
        printf "[MEASURE] %s %s\n" "$(printf "%s\n" "$out" | grep -o '"status":"[A-Z_]*"' | head -1 | cut -d'"' -f4)" "$(basename "$f")"
    else
        printf "[MEASURE] DROP %s (no verdict line)\n" "$(basename "$f")"
    fi
}
export -f run_file verdict_of run_one
export PROFILE THEME ART_DIR NDJSON BUILD_DIR

printf '%s\n' "${FILES[@]}" | xargs -P "$PAR" -I {} bash -c 'run_file "$@"' _ {}

# Serial retry for drops.
mapfile -t GOT < <(node -e '
const fs = require("fs");
const got = new Set();
for (const line of fs.readFileSync(process.argv[1], "utf8").split("\n")) {
    if (!line.startsWith("{")) continue;
    try { got.add(JSON.parse(line).case); } catch (e) { /* skip malformed */ }
}
console.log([...got].join("\n"));
' "$NDJSON")
for f in "${FILES[@]}"; do
    name="$(basename "$f")"; name="${name%.*}"
    if ! printf '%s\n' "${GOT[@]}" | grep -qx "$name"; then
        echo "[MEASURE] retry $(basename "$f")" >&2
        run_file "$f"
    fi
done

COUNT=$(grep -c '^{' "$NDJSON" || true)
echo "[MEASURE] verdicts=$COUNT" >&2

UPDATE_ARG=""
if [ "${A2UI_MEASURE_UPDATE:-0}" = "1" ]; then
  UPDATE_ARG="--update"
fi
node "$PKG_DIR/scripts/check.js" "$NDJSON" "$BASELINE" --profile "$PROFILE_ID" --theme "$THEME" $UPDATE_ARG
exit $?
