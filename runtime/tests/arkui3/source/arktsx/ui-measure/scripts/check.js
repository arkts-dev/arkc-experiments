#!/usr/bin/env node
/*
 * Compiler-test comparison: verdicts.ndjson (this run) vs baseline/<profile>-<theme>.json
 * (committed expectation). Drift fails with exit 1; --update blesses the baseline
 * from the current verdicts; usage errors exit 2.
 *
 *   node scripts/check.js <verdicts.ndjson> <baseline.json> --profile us --theme light [--update]
 */
const fs = require("fs");
const path = require("path");

function usage(message) {
    if (message) console.error("[MEASURE] usage error: " + message);
    console.error("usage: check.js <verdicts.ndjson> <baseline.json> --profile <id> --theme <light|dark> [--update]");
    process.exit(2);
}

const args = process.argv.slice(2);
const positional = [];
let profile = "";
let theme = "";
let update = false;
for (let i = 0; i < args.length; i++) {
    const a = args[i];
    if (a === "--update") update = true;
    else if (a === "--profile") profile = args[++i];
    else if (a === "--theme") theme = args[++i];
    else if (a.startsWith("--")) usage("unknown option " + a);
    else positional.push(a);
}
if (positional.length !== 2) usage("expected exactly two file arguments");
if (!profile) usage("--profile is required");
if (!theme) usage("--theme is required");
const [ndjsonPath, baselinePath] = positional;

function readVerdicts(file) {
    const verdicts = new Map();
    if (!fs.existsSync(file)) return verdicts;
    for (const line of fs.readFileSync(file, "utf8").split("\n")) {
        if (!line.startsWith("{")) continue;
        try {
            const v = JSON.parse(line);
            if (v && v.case) verdicts.set(v.case, v);
        } catch (e) {
            // skip malformed lines — a dropped/mangled verdict shows up as a missing case
        }
    }
    return verdicts;
}

const verdicts = readVerdicts(ndjsonPath);
if (verdicts.size === 0) {
    console.error(`[MEASURE] no verdicts in ${ndjsonPath} — run scripts/measure.sh first`);
    process.exit(2);
}

// ---- Baseline update (bless) mode -----------------------------------------
if (update) {
    const baseline = baselineFromVerdicts(verdicts, profile, theme);
    fs.mkdirSync(path.dirname(baselinePath), { recursive: true });
    fs.writeFileSync(baselinePath, stringifyBaseline(baseline) + "\n");
    console.log(`[MEASURE] blessed ${baselinePath}: ${verdicts.size} cases, ` +
        `composite mean ${mean([...verdicts.values()].map((v) => v.overall && v.overall.composite).filter((x) => typeof x === "number")).toFixed(3)}`);
    process.exit(0);
}

// ---- Compare mode ----------------------------------------------------------
if (!fs.existsSync(baselinePath)) {
    console.error(`[MEASURE] baseline missing: ${baselinePath}`);
    console.error(`[MEASURE] bless it first: A2UI_PROFILE=profiles/${profile}.json A2UI_THEME=${theme} A2UI_MEASURE_UPDATE=1 npm run measure`);
    process.exit(2);
}
const baseline = JSON.parse(fs.readFileSync(baselinePath, "utf8"));
const tolerance = typeof baseline.tolerance === "number" ? baseline.tolerance : 0.05;
const diffs = [];
const baselineCases = baseline.cases || {};

for (const name of Object.keys(baselineCases).sort()) {
    const expected = baselineCases[name];
    const actual = verdicts.get(name);
    if (!actual) {
        diffs.push(`REMOVED case ${name} (in baseline, no verdict this run)`);
        continue;
    }
    if (actual.status !== expected.status) {
        diffs.push(`${name} status ${expected.status} -> ${actual.status}`);
    }
    if (typeof expected.composite === "number" && actual.overall && typeof actual.overall.composite === "number") {
        if (Math.abs(expected.composite - actual.overall.composite) > tolerance) {
            diffs.push(`${name} composite ${expected.composite.toFixed(3)} -> ${actual.overall.composite.toFixed(3)} (tol ${tolerance})`);
        }
    }
    const expGates = [...(expected.gates || [])].sort().join("|");
    const actGates = [...(actual.gates || [])].sort().join("|");
    if (expGates !== actGates) {
        diffs.push(`${name} gates [${expGates}] -> [${actGates}]`);
    }
    const expVector = (expected.featureVector && expected.featureVector.values) || [];
    const actVector = (actual.featureVector && actual.featureVector.values) || [];
    const mask = (expected.featureVector && expected.featureVector.mask) || [];
    for (let i = 0; i < expVector.length; i++) {
        if (mask[i] === 1 && typeof actVector[i] === "number") {
            if (Math.abs(expVector[i] - actVector[i]) > tolerance) {
                diffs.push(`${name} ${vectorName(expected, i)} ${expVector[i].toFixed(3)} -> ${actVector[i].toFixed(3)} (tol ${tolerance})`);
            }
        }
    }
    const expMask = mask.join(",");
    const actMask = ((actual.featureVector && actual.featureVector.mask) || []).join(",");
    if (expMask !== actMask) {
        diffs.push(`${name} featureVector.mask changed (${expMask} -> ${actMask})`);
    }
}
for (const name of [...verdicts.keys()].sort()) {
    if (!baselineCases[name]) {
        diffs.push(`NEW case ${name} (no baseline entry)`);
    }
}

// Corpus-level: violation-rule tallies with slack — a rule that suddenly fires
// on many more (or fewer) screens is a class-level regression, not noise.
const expectedRules = ruleTallies(Object.values(baselineCases));
const actualRules = ruleTallies([...verdicts.values()]);
for (const rule of new Set([...Object.keys(expectedRules), ...Object.keys(actualRules)])) {
    const exp = expectedRules[rule] || 0;
    const act = actualRules[rule] || 0;
    const slack = Math.max(2, Math.ceil(0.1 * Math.max(1, exp)));
    if (Math.abs(exp - act) > slack) {
        diffs.push(`rule ${rule} fired on ${exp} -> ${act} baseline cases (slack ${slack})`);
    }
}

if (diffs.length > 0) {
    for (const d of diffs) console.log(`[MEASURE-DIFF] ${d}`);
    console.log(`[MEASURE] FAIL ${diffs.length} diff(s) over ${verdicts.size} verdict(s) vs ${baselinePath}`);
    process.exit(1);
}
console.log(`[MEASURE] PASS ${verdicts.size} verdict(s) match ${baselinePath} (tolerance ${tolerance})`);
process.exit(0);

// ---- helpers ----------------------------------------------------------------
function vectorName(expected, index) {
    const names = (expected.featureVector && expected.featureVector.names) || [];
    return names[index] || `featureVector[${index}]`;
}

/** Rules of an entry in either shape: a baseline entry carries violationRules,
 *  a fresh verdict carries suggestions. */
function rulesOf(entry) {
    if (entry.violationRules) return entry.violationRules;
    const rules = new Set();
    for (const s of entry.suggestions || []) {
        if (s.rule) rules.add(s.rule);
    }
    return [...rules];
}

function ruleTallies(cases) {
    const rules = {};
    for (const entry of cases) {
        for (const rule of rulesOf(entry)) {
            rules[rule] = (rules[rule] || 0) + 1;
        }
    }
    return rules;
}

function round4(value) {
    return typeof value === "number" ? Math.round(value * 10000) / 10000 : value;
}

function mean(values) {
    return values.length === 0 ? 0 : values.reduce((a, b) => a + b, 0) / values.length;
}

function baselineFromVerdicts(verdicts, profile, theme) {
    const cases = {};
    for (const name of [...verdicts.keys()].sort()) {
        const v = verdicts.get(name);
        const entry = { status: v.status };
        if (v.reason) entry.reason = v.reason;
        if (v.overall && typeof v.overall.composite === "number") {
            entry.composite = round4(v.overall.composite);
        }
        if (v.axes) {
            const axes = {};
            for (const axis of Object.keys(v.axes).sort()) {
                axes[axis] = round4(v.axes[axis]);
            }
            entry.axes = axes;
        }
        if (v.featureVector) {
            entry.featureVector = {
                version: v.featureVector.version,
                names: v.featureVector.names,
                mask: v.featureVector.mask,
                values: (v.featureVector.values || []).map(round4),
            };
        }
        if (v.gates && v.gates.length > 0) entry.gates = v.gates;
        // Compact rule list, not full suggestions: observed/directive text cites
        // live pixel values and would make the committed baseline noisy — the
        // check compares rule tallies, the report reads verdicts.ndjson.
        const rules = new Set();
        for (const s of v.suggestions || []) {
            if (s.rule) rules.add(s.rule);
        }
        if (rules.size > 0) entry.violationRules = [...rules].sort();
        cases[name] = entry;
    }
    return { schema: "ui-measure-baseline/1", profile, theme, cases };
}

/** Like JSON.stringify(value, null, 2) but with arrays inlined — the baseline's
 *  mask/values/gates arrays stay one line each so value drift reads as one-line
 *  diffs instead of 16-line blocks. */
function stringifyBaseline(value, indent = "") {
    if (Array.isArray(value)) {
        const inner = value.map((item) => stringifyBaseline(item, indent)).join(", ");
        return inner.includes("\n") ? `[\n${indent}  ${inner.split("\n").join("\n  ")}\n${indent}]` : `[${inner}]`;
    }
    if (value !== null && typeof value === "object") {
        const entries = Object.entries(value)
            .map(([key, item]) => `${indent}  ${JSON.stringify(key)}: ${stringifyBaseline(item, indent + "  ")}`)
            .join(",\n");
        return entries ? `{\n${entries}\n${indent}}` : "{}";
    }
    return JSON.stringify(value);
}
