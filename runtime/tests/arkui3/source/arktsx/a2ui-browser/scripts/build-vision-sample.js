#!/usr/bin/env node
/*
 * Builds build/vision-sample.json: a diverse, content-rendering subset of cases for
 * the vision render-correctness pass. Each entry carries absolute paths (screenshot,
 * source JSON), the ===CASE_DESCRIPTION=== block, and the expected component list, so
 * a vision agent can Read the PNG + JSON and judge the render.
 */
const fs = require("fs");
const path = require("path");

const pkgDir = path.resolve(__dirname, "..");
const manifest = require(path.join(pkgDir, "build", "vision-manifest.json"));
const shotDir = path.join(pkgDir, "build", "screenshots");
const MS = "===CASE_JSON_START===", ME = "===CASE_JSON_END===";

function payload(p) {
    let t = fs.readFileSync(p, "utf8");
    if (t.charCodeAt(0) === 0xFEFF) t = t.slice(1);
    const s = t.indexOf(MS), e = t.indexOf(ME);
    const body = s >= 0 && e > s ? t.slice(s + MS.length, e).trim() : t.trim();
    try { return JSON.parse(body); } catch (_) { return null; }
}
function componentsOf(jsonPath) {
    const j = payload(jsonPath);
    if (!j) return [];
    const uc = (Array.isArray(j) ? j : [j]).find(m => m && m.updateComponents);
    if (!uc) return [];
    const names = uc.updateComponents.components.map(c => c.component || "?");
    // de-dup preserving order
    return [...new Set(names)];
}

// Keep files that actually rendered content, spread across top-level categories.
const usable = manifest.filter(m => m.status === "OK" && m.pngBytes >= 1500);
const byDir = {};
for (const m of usable) {
    const d = m.rel.split("/")[0];
    (byDir[d] = byDir[d] || []).push(m);
}
const SAMPLE_PER_DIR = 6;
const sample = [];
for (const d of Object.keys(byDir).sort()) {
    // prefer entries with a description, then larger renders
    const arr = byDir[d].sort((a, b) => {
        if (!!a.description !== !!b.description) return a.description ? -1 : 1;
        return b.pngBytes - a.pngBytes;
    });
    sample.push(...arr.slice(0, SAMPLE_PER_DIR));
}

const out = sample.map(m => ({
    rel: m.rel,
    png: path.join(shotDir, path.basename(m.png)),
    jsonPath: m.jsonPath,
    description: m.description,
    expectedComponents: componentsOf(m.jsonPath),
    pngBytes: m.pngBytes,
}));
fs.writeFileSync(path.join(pkgDir, "build", "vision-sample.json"), JSON.stringify(out, null, 1));
console.log("vision sample:", out.length, "files across", Object.keys(byDir).length, "dirs");
console.log("by dir:", JSON.stringify(Object.fromEntries(
    Object.keys(byDir).sort().map(d => [d, out.filter(x => x.rel.startsWith(d + "/") || x.rel === d).length])
), null, 0));
