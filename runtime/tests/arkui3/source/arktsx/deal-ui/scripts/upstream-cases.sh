#!/usr/bin/env bash
#
# Discover the upstream DEAL corpora into the list files the demo runners read.
#
#   npm run upstream:discover
#   DEAL_ROOT=/path/to/deal DEALUI_ROOT=/path/to/deal-ui npm run upstream:discover
#
# `../deal` is the language's reference implementation and `../deal-ui` the UI
# layer's; both live beside this checkout rather than inside it, so the roots are
# environment variables and the lists are what crosses the boundary. Writing a
# list rather than walking from ArkTS keeps the discovery legible (`find`, one
# line per rule) and keeps the runners' CLI exactly as it was: they take
# `CLI_ARGS="@<list>"` and know nothing about where the cases came from.
#
# Two lists, because they answer different questions:
#
#   deal.txt    the reference implementation's whole `test/` tree — the corpus
#               `deal:coverage` scores the front end against and
#               `deal:conformance` runs the interpreter against
#   dealui.txt  the UI layer's own DEAL source: its library (`ui/`) and its
#               example apps (`examples/`), which are real programs written in
#               the language, plus this repo's vendored copies of the examples
#
# Paths are written relative to this package, so a report reads the same whoever
# ran it.

set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
DEAL_ROOT=${DEAL_ROOT:-$ROOT/../../../deal}
DEALUI_ROOT=${DEALUI_ROOT:-$ROOT/../../../deal-ui}
OUT="$ROOT/.upstream"

missing=0
for root in "$DEAL_ROOT" "$DEALUI_ROOT"; do
    if [[ ! -d "$root" ]]; then
        echo "ERROR: no corpus at $root" >&2
        echo "       set DEAL_ROOT / DEALUI_ROOT to the checkout of ../deal and ../deal-ui" >&2
        missing=1
    fi
done
[[ "$missing" -eq 0 ]] || exit 2

mkdir -p "$OUT"

# The three case trees, which is what the reference harness runs: `conformance`
# (one language rule per file, each stating its expectation), `features-iss0111`
# (feature slices with a `record.sidecar.json`), and `e2e` (whole programs, one
# directory each). The rest of `test/` — `ir-goldens`, `fixtures`,
# `project-graph-fixtures` — are inputs to that harness's Java unit tests, not
# cases with expectations, so scoring them would only inflate the "unstated"
# bucket.
#
# The reference harness prunes `test/conformance/host-fixtures`: those are host
# bindings an embedding program supplies, not cases the language answers.
deal_cases() {
    for tree in conformance features-iss0111 e2e; do
        find "$DEAL_ROOT/test/$tree" \
            -path "$DEAL_ROOT/test/conformance/host-fixtures" -prune -o \
            -name '*.deal' -print
    done
}

dealui_cases() {
    find "$DEALUI_ROOT/ui" "$DEALUI_ROOT/examples" "$ROOT/examples" \
        -name '*.deal' -print 2>/dev/null
}

relative() {
    # `realpath --relative-to` is the whole answer; the loop is only so a list
    # stays readable when the corpus is somewhere else entirely.
    while IFS= read -r path; do
        realpath --relative-to="$ROOT" "$path"
    done | sort
}

deal_cases | relative > "$OUT/deal.txt"
dealui_cases | relative > "$OUT/dealui.txt"

count() {
    wc -l < "$1" | tr -d ' '
}

echo "upstream corpora discovered:"
echo "  DEAL_ROOT    $DEAL_ROOT"
echo "  DEALUI_ROOT  $DEALUI_ROOT"
echo "  deal.txt     $(count "$OUT/deal.txt") .deal files -> $OUT/deal.txt"
echo "  dealui.txt   $(count "$OUT/dealui.txt") .deal files -> $OUT/dealui.txt"
