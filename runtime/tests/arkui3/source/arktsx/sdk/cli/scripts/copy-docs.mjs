#!/usr/bin/env node
/*
 * Copies the UI framework topic docs from docs/second-brain/20_UI_Framework/
 * into dist/docs/framework/ (including the Incremental Engine guide, which
 * lives in that folder), and the Coding Standards guide from
 * docs/second-brain/40_Development_Workflow/ into dist/docs/ so they ship
 * alongside the bundled CLI and can be located by the `arkui3 help` overview.
 */
import { readdirSync, mkdirSync, copyFileSync, rmSync, existsSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = dirname(fileURLToPath(import.meta.url));
const pkgRoot = join(__dirname, "..");

// CLI lives at <repo>/arktsx/sdk/cli, so the repo root is 3 levels up.
const secondBrainDir = join(pkgRoot, "..", "..", "..", "docs", "second-brain");

// --- Framework topic docs -> dist/docs/framework ---
const sourceDir = join(secondBrainDir, "20_UI_Framework");
const destDir = join(pkgRoot, "dist", "docs", "framework");

if (!existsSync(sourceDir)) {
  console.warn(`[copy-docs] source not found: ${sourceDir} — skipping (docs/second-brain absent)`);
  process.exit(0);
}

// Fresh destination
rmSync(destDir, { recursive: true, force: true });
mkdirSync(destDir, { recursive: true });

let count = 0;
for (const entry of readdirSync(sourceDir)) {
  if (!entry.endsWith(".md")) continue;
  copyFileSync(join(sourceDir, entry), join(destDir, entry));
  count++;
}
console.log(`[copy-docs] copied ${count} markdown file(s) -> ${destDir}`);

// --- Top-level guides -> dist/docs/<name>.md ---
const docsRoot = join(pkgRoot, "dist", "docs");
mkdirSync(docsRoot, { recursive: true });

// Only dist/docs/framework is wiped above, so a guide copied under its old
// spaced name by a previous build would otherwise linger alongside the new one.
rmSync(join(docsRoot, "Coding Standards.md"), { force: true });

const topLevelGuides = [
  // source: <second-brain>/<sub>/<name>, dest filename
  { src: join(secondBrainDir, "40_Development_Workflow", "Coding_Standards.md"), dest: "Coding_Standards.md" },
];

for (const guide of topLevelGuides) {
  if (existsSync(guide.src)) {
    const destPath = join(docsRoot, guide.dest);
    copyFileSync(guide.src, destPath);
    console.log(`[copy-docs] copied ${guide.dest} -> ${destPath}`);
  } else {
    console.warn(`[copy-docs] ${guide.dest} not found at ${guide.src} — skipping`);
  }
}
