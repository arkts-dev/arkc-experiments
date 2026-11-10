#!/usr/bin/env node
/*
 * Aggregates the per-file NDJSON produced by sweep.sh into build/a2ui-sweep-report.json
 * and prints a summary with per-status counts and the failing files.
 */
const fs = require("fs");

const ndjsonPath = process.argv[2];
const outPath = process.argv[3];
const aesthPath = process.argv[4];
const baselinePath = process.argv[5];
if (!ndjsonPath || !outPath) {
    console.error("usage: sweep-aggregate.js <ndjson> <out.json> [aesthetics.ndjson] [baseline.json]");
    process.exit(2);
}

const lines = fs.readFileSync(ndjsonPath, "utf8").split("\n");
const arr = [];
for (const line of lines) {
    const i = line.indexOf("{");
    if (i < 0) continue;
    try {
        arr.push(JSON.parse(line.slice(i)));
    } catch (e) {
        // ignore malformed lines
    }
}
arr.sort((a, b) => (a.path < b.path ? -1 : a.path > b.path ? 1 : 0));

// --- Aesthetics (optional): merge per-case axes into entries, build baseline ---
let aesth = [];
if (aesthPath) {
    try {
        for (const line of fs.readFileSync(aesthPath, "utf8").split("\n")) {
            const i = line.indexOf("{");
            if (i < 0) continue;
            try {
                aesth.push(JSON.parse(line.slice(i)));
            } catch (e) {
                // ignore malformed lines
            }
        }
    } catch (e) {
        // aesthetics ndjson is optional
    }
}
const byPath = new Map(aesth.map((r) => [r.screenId, r]));
const AXES = ["alignment", "spacing", "contrast", "balance", "density", "typography", "consistency", "churn"];
for (const e of arr) {
    const r = byPath.get(e.path);
    if (!r) continue;
    const vs = r.violations || [];
    e.aesthetics = {
        axes: r.axes || {},
        violations: vs.length,
        gates: vs.filter((v) => v.severity === "gate").length,
        warns: vs.filter((v) => v.severity === "warn").length,
    };
}
function distribution(values) {
    if (values.length === 0) return { assessed: 0 };
    const s = [...values].sort((a, b) => a - b);
    const mid = s.length >> 1;
    return {
        assessed: s.length,
        min: s[0],
        median: s.length % 2 ? s[mid] : (s[mid - 1] + s[mid]) / 2,
        mean: s.reduce((a, b) => a + b, 0) / s.length,
        max: s[s.length - 1],
    };
}
if (baselinePath) {
    const baseline = { cases: aesth.length, axes: {}, rules: {}, gates: 0, warns: 0 };
    for (const axis of AXES) {
        const vals = aesth
            .map((r) => (r.axes || {})[axis])
            .filter((v) => typeof v === "number" && v >= 0);
        baseline.axes[axis] = distribution(vals);
    }
    for (const r of aesth) {
        for (const v of r.violations || []) {
            baseline.rules[v.rule] = (baseline.rules[v.rule] || 0) + 1;
            if (v.severity === "gate") baseline.gates++;
            else if (v.severity === "warn") baseline.warns++;
        }
    }
    fs.writeFileSync(baselinePath, JSON.stringify(baseline, null, 2));
    console.log("[A2UI-AESTHETICS] baseline over " + baseline.cases + " cases:");
    for (const axis of AXES) {
        const d = baseline.axes[axis];
        if (!d.assessed) continue;
        console.log(
            "  " + axis.padEnd(11) + "min " + d.min.toFixed(2) + "  median " + d.median.toFixed(2) +
            "  mean " + d.mean.toFixed(2) + "  max " + d.max.toFixed(2) + "  (n=" + d.assessed + ")"
        );
    }
    const topRules = Object.entries(baseline.rules).sort((a, b) => b[1] - a[1]).slice(0, 8);
    if (topRules.length > 0) {
        console.log("  top rules: " + topRules.map(([k, n]) => k + " x" + n).join(", "));
    }
    console.log("[A2UI-AESTHETICS] wrote " + baselinePath);
}

fs.writeFileSync(outPath, JSON.stringify(arr, null, 0));

const tally = {};
for (const e of arr) tally[e.status] = (tally[e.status] || 0) + 1;
console.log("[A2UI-SWEEP] SUMMARY total=" + arr.length + " " + JSON.stringify(tally));
console.log("[A2UI-SWEEP] wrote " + outPath);

const order = ["CRASH", "PARSE_ERROR", "EMPTY", "OK"];
for (const status of order) {
    const list = arr.filter((e) => e.status === status);
    if (list.length === 0) continue;
    console.log("[" + status + "] " + list.length + ":");
    for (const e of list.slice(0, 60)) {
        console.log("   " + e.path + "  ::  " + String(e.reason || "").slice(0, 160));
    }
    if (list.length > 60) console.log("   ... (" + (list.length - 60) + " more)");
}
