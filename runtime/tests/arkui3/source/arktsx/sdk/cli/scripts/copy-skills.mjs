#!/usr/bin/env node
/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

/*
 * Copies the repo's Claude Code skills (.claude/skills/) into dist/skills/ so
 * they ship alongside the bundled CLI and inside the SDK distribution — the
 * same way copy-docs.mjs ships the framework docs and Coding Standards. Skills
 * are the developer-facing guidance for authoring against the SDK's packages
 * (e.g. preso-deck for building presentations with @arktsx/preso).
 */import { readdirSync, mkdirSync, copyFileSync, rmSync, existsSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = dirname(fileURLToPath(import.meta.url));
const pkgRoot = join(__dirname, "..");

// CLI lives at <repo>/arktsx/sdk/cli, so the repo root is 3 levels up.
const skillsDir = join(pkgRoot, "..", "..", "..", ".claude", "skills");
const destDir = join(pkgRoot, "dist", "skills");

if (!existsSync(skillsDir)) {
  console.warn(`[copy-skills] source not found: ${skillsDir} — skipping (.claude/skills absent)`);
  process.exit(0);
}

rmSync(destDir, { recursive: true, force: true });

function copyTree(src, dest) {
  mkdirSync(dest, { recursive: true });
  for (const entry of readdirSync(src, { withFileTypes: true })) {
    const srcPath = join(src, entry.name);
    const destPath = join(dest, entry.name);
    if (entry.isDirectory()) {
      copyTree(srcPath, destPath);
    } else {
      copyFileSync(srcPath, destPath);
    }
  }
}

function countTree(dir) {
  let count = 0;
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) count += countTree(join(dir, entry.name));
    else count += 1;
  }
  return count;
}

copyTree(skillsDir, destDir);
console.log(`[copy-skills] copied ${countTree(destDir)} skill file(s) -> ${destDir}`);
