#!/usr/bin/env node
/*
 * Merges build/vision-verdicts-*.json (from the vision agents) into a single
 * build/vision-report.json and prints a tally + grouped issues.
 */
const fs = require("fs");
const path = require("path");
const pkgDir = path.resolve(__dirname, "..");

const all = [];
for (let i = 1; i <= 12; i++) {
    const p = path.join(pkgDir, "build", `vision-verdicts-${i}.json`);
    if (fs.existsSync(p)) {
        try { all.push(...JSON.parse(fs.readFileSync(p, "utf8"))); } catch (e) { console.error("bad", p, e.message); }
    }
}

fs.writeFileSync(path.join(pkgDir, "build", "vision-report.json"), JSON.stringify(all, null, 1));

const tally = {};
for (const v of all) tally[v.verdict] = (tally[v.verdict] || 0) + 1;
console.log("VISION AUDIT — " + all.length + " files judged");
console.log("  verdicts: " + JSON.stringify(tally));

const bad = all.filter(v => v.verdict !== "CORRECT");
console.log("\nNon-CORRECT (" + bad.length + "):");
for (const v of bad) {
    console.log("  [" + v.verdict + "] " + v.rel + " — " + (v.issues || []).join("; ").slice(0, 160));
}

// crude issue clustering
const clusters = {};
for (const v of bad) for (const iss of (v.issues || [])) {
    const k = iss.toLowerCase();
    let label = "other";
    if (/text|label|content|missing.*component|absent/.test(k)) label = "missing-text/component";
    else if (/button|second|third/.test(k)) label = "missing-button/child";
    else if (/color|theme|dark|contrast/.test(k)) label = "color/theme";
    else if (/layout|overlap|overflow|align|size|truncat/.test(k)) label = "layout";
    else if (/blank|empty/.test(k)) label = "blank";
    else if (/image|icon/.test(k)) label = "image/icon";
    (clusters[label] = clusters[label] || []).push(v.rel);
}
console.log("\nIssue clusters:");
for (const [k, arr] of Object.entries(clusters).sort((a, b) => b[1].length - a[1].length)) {
    console.log("  " + k + ": " + arr.length);
}
