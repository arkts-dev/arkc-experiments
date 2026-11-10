#!/usr/bin/env node
/*
 * Corpus report from verdicts.ndjson: cases ranked worst-composite-first with
 * status/gates/weakest axes, plus standing guidelines — rules that fired on
 * >= 2 screens are class-level problems worth promoting into generation-time
 * guidance (mirrors arktsx.aesthetics standingGuidelines).
 *
 *   node scripts/report.js build/measure/verdicts.ndjson
 */
const fs = require("fs");

const ndjsonPath = process.argv[2];
if (!ndjsonPath) {
    console.error("usage: report.js <verdicts.ndjson>");
    process.exit(2);
}

const verdicts = [];
for (const line of (fs.existsSync(ndjsonPath) ? fs.readFileSync(ndjsonPath, "utf8") : "").split("\n")) {
    if (!line.startsWith("{")) continue;
    try {
        const v = JSON.parse(line);
        if (v && v.case) verdicts.push(v);
    } catch (e) {
        // skip malformed lines
    }
}
if (verdicts.length === 0) {
    console.error(`[MEASURE] no verdicts in ${ndjsonPath} — run scripts/measure.sh first`);
    process.exit(2);
}

const ranked = [...verdicts].sort((a, b) => score(a) - score(b));
function score(v) {
    return v.overall && typeof v.overall.composite === "number" ? v.overall.composite : -1;
}

console.log(`[MEASURE] report over ${verdicts.length} case(s), worst composite first:\n`);
for (const v of ranked) {
    const composite = score(v).toFixed(2);
    const gates = (v.gates || []).length > 0 ? ` gates=${v.gates.length}` : "";
    const suggestions = (v.suggestions || []).length;
    const weakest = weakestAxes(v);
    const assessed = v.overall && typeof v.overall.assessedAxes === "number"
        ? `${v.overall.assessedAxes}/${v.overall.totalAxes} axes`
        : "";
    console.log(`  ${composite.padStart(5)}  ${v.status.padEnd(11)} ${v.case}${gates}` +
        (assessed ? `  ${assessed}` : "") +
        (weakest ? `  weakest: ${weakest}` : "") +
        (suggestions ? `  (${suggestions} suggestion(s))` : ""));
}

console.log(`\n[MEASURE] standing guidelines (rule fired on >= 2 screens):\n`);
for (const guideline of standingGuidelines(verdicts)) {
    console.log(`  - ${guideline}`);
}

function weakestAxes(v, count = 3) {
    if (!v.axes) return "";
    const entries = Object.entries(v.axes)
        .filter(([, value]) => typeof value === "number" && value >= 0)
        .sort((a, b) => a[1] - b[1])
        .slice(0, count)
        .map(([name, value]) => `${name} ${value.toFixed(2)}`);
    return entries.join(", ");
}

function standingGuidelines(verdicts) {
    const counts = new Map();
    const firstSeen = new Map();
    for (const v of verdicts) {
        const seen = new Set();
        for (const s of v.suggestions || []) {
            if (!s.rule || seen.has(s.rule)) continue;
            seen.add(s.rule);
            counts.set(s.rule, (counts.get(s.rule) || 0) + 1);
            if (!firstSeen.has(s.rule)) firstSeen.set(s.rule, s);
        }
    }
    const guidelines = [];
    for (const [rule, count] of [...counts.entries()].sort((a, b) => b[1] - a[1])) {
        if (count < 2) continue;
        const example = firstSeen.get(rule);
        const expected = example.expected ? `Always ${lowerFirst(example.expected)}` : `Review rule ${rule}`;
        guidelines.push(`${expected} — '${rule}' fired on ${count} of ${verdicts.length} screens ` +
            `(e.g. ${example.componentId}: ${example.observed}).`);
    }
    return guidelines;
}

function lowerFirst(text) {
    return text.length === 0 ? text : text.charAt(0).toLowerCase() + text.slice(1);
}
