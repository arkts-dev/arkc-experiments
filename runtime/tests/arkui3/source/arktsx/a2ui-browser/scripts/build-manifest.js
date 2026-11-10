#!/usr/bin/env node
/*
 * Builds build/vision-manifest.json: one entry per case file with its screenshot
 * path, source JSON path, sweep status, PNG byte size, and the human-readable
 * ===CASE_DESCRIPTION=== block (expected-result context for vision analysis).
 */
const fs = require("fs");
const path = require("path");

const pkgDir = path.resolve(__dirname, "..");
const report = require(path.join(pkgDir, "build", "a2ui-sweep-report.json"));
const CASES = process.env.A2UI_CASES_DIR ||
    path.resolve(pkgDir, "../../../hq-a2ui/A2UIRender/entry/src/main/resources/rawfile");
const shotDir = path.join(pkgDir, "build", "screenshots");

function sanitize(rel) {
    let s = rel.replace(/\//g, "_");
    if (s.endsWith(".json")) s = s.slice(0, -5);
    return s + ".png";
}

const manifest = [];
for (const e of report) {
    const png = path.join(shotDir, sanitize(e.path));
    const jsonPath = path.join(CASES, e.path);
    let description = "";
    try {
        const raw = fs.readFileSync(jsonPath, "utf8");
        const m = raw.indexOf("===CASE_DESCRIPTION_START===");
        const n = raw.indexOf("===CASE_DESCRIPTION_END===");
        if (m >= 0 && n > m) description = raw.slice(m + "===CASE_DESCRIPTION_START===".length, n).trim();
    } catch (_) {}
    let pngBytes = 0;
    try { pngBytes = fs.statSync(png).size; } catch (_) {}
    manifest.push({ rel: e.path, status: e.status, png, pngBytes, jsonPath, description });
}

fs.writeFileSync(path.join(pkgDir, "build", "vision-manifest.json"), JSON.stringify(manifest, null, 1));

const tiny = manifest.filter(m => m.pngBytes < 1500);
const small = manifest.filter(m => m.pngBytes >= 1500 && m.pngBytes < 5000);
const big = manifest.filter(m => m.pngBytes >= 5000);
console.log("manifest entries:", manifest.length);
console.log(`png bytes: <1500 (tiny/blank?):${tiny.length}  1500-5000:${small.length}  >=5000:${big.length}`);
console.log("with description:", manifest.filter(m => m.description.length > 0).length);
console.log("tiny samples:", tiny.slice(0, 12).map(m => `${m.rel}(${m.pngBytes}B)`));
