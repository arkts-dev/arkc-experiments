#!/usr/bin/env node
/*
 * Aggregates the per-case [A2UI-REPAIR] NDJSON produced by sweep-repair.sh into
 * build/a2ui-repair-baseline.json: per-axis before/after distributions, median
 * deltas, corpus counts, and a regression flag when a non-target axis degrades.
 */
const fs = require("fs");

const ndjsonPath = process.argv[2];
const outPath = process.argv[3];
if (!ndjsonPath || !outPath) {
    console.error("usage: repair-aggregate.js <repair.ndjson> <baseline.json>");
    process.exit(2);
}

const AXES = ["alignment", "spacing", "contrast", "balance", "symmetry", "density", "typography", "consistency", "churn"];
const TARGET_AXES = ["spacing", "contrast"]; // the two axes the mechanical fixes address
const REGRESSION_TOLERANCE = 0.05;

const rows = [];
for (const line of fs.readFileSync(ndjsonPath, "utf8").split("\n")) {
    const i = line.indexOf("{");
    if (i < 0) continue;
    try {
        rows.push(JSON.parse(line.slice(i)));
    } catch (e) {
        // ignore malformed lines
    }
}
rows.sort((a, b) => (a.path < b.path ? -1 : a.path > b.path ? 1 : 0));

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

function axisValues(rows, phase, axis) {
    return rows
        .map((r) => ((r[phase] || {}).axes || {})[axis])
        .filter((v) => typeof v === "number" && v >= 0);
}

const axesOut = {};
const regressions = [];
for (const axis of AXES) {
    const before = distribution(axisValues(rows, "before", axis));
    const after = distribution(axisValues(rows, "after", axis));
    const entry = { before, after };
    if (before.assessed > 0 && after.assessed > 0) {
        entry.medianDelta = after.median - before.median;
        if (!TARGET_AXES.includes(axis) && entry.medianDelta < -REGRESSION_TOLERANCE) {
            regressions.push({ axis, medianDelta: entry.medianDelta });
        }
    }
    axesOut[axis] = entry;
}

let repaired = 0;
let fixpointReached = 0;
let appliedTotal = 0;
const iterationHistogram = {};
for (const r of rows) {
    if ((r.appliedFixes || 0) > 0) repaired++;
    if (r.fixpoint) fixpointReached++;
    appliedTotal += r.appliedFixes || 0;
    const it = String(r.iterations ?? 0);
    iterationHistogram[it] = (iterationHistogram[it] || 0) + 1;
}

const baseline = {
    cases: rows.length,
    repaired,
    fixpointReached,
    appliedFixes: appliedTotal,
    iterationHistogram,
    regressions: regressions.length > 0 ? regressions : false,
    axes: axesOut,
};
fs.writeFileSync(outPath, JSON.stringify(baseline, null, 2) + "\n");

const pad = (s, n) => String(s).padEnd(n);
console.log(`[A2UI-REPAIR] cases=${rows.length} repaired=${repaired} fixes=${appliedTotal} fixpoint=${fixpointReached}`);
console.log(`${pad("axis", 14)}${pad("median before", 15)}${pad("median after", 15)}${pad("delta", 10)}assessed`);
for (const axis of AXES) {
    const e = axesOut[axis];
    if (!e.before.assessed || !e.after.assessed) {
        console.log(`${pad(axis, 14)}${pad("-", 15)}${pad("-", 15)}${pad("-", 10)}${e.before.assessed}/${e.after.assessed}`);
        continue;
    }
    const flag = regressions.some((x) => x.axis === axis) ? " REGRESSION" : "";
    console.log(
        `${pad(axis, 14)}${pad(e.before.median.toFixed(3), 15)}${pad(e.after.median.toFixed(3), 15)}${pad(
            (e.medianDelta >= 0 ? "+" : "") + e.medianDelta.toFixed(3),
            10
        )}${e.after.assessed}${flag}`
    );
}
console.log(`[A2UI-REPAIR] wrote ${outPath}`);
