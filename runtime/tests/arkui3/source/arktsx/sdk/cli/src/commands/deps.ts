/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { Command } from "commander";
import * as fs from "fs";
import * as path from "path";
import { loadAppConfig } from "../config";
import { resolveSdkRoot } from "../utils/sdkRoot";
import { Message } from "../utils/message";
import { discoverSdkPackages } from "../utils/sdk-packages";

interface DepInfo {
  name: string;
  version: string;
  kind: "sdk" | "workspace" | "npm" | "file" | "unknown";
  resolved: string;
}

function resolveDependency(
  name: string,
  version: string,
  cwd: string,
  sdkRoot: string,
): DepInfo {
  if (name === "arkui3" && version === "sdk") {
    return {
      name,
      version,
      kind: "sdk",
      resolved: sdkRoot,
    };
  }

  if (version.startsWith("file:")) {
    const relPath = version.slice(5);
    const absPath = path.resolve(cwd, relPath);
    return {
      name,
      version,
      kind: "file",
      resolved: fs.existsSync(absPath) ? absPath : `${absPath} (not found)`,
    };
  }

  // Workspace wildcard (e.g. arktsx.libc: "*")
  if (version === "*" || version === "workspace:*") {
    const shortName = name.replace(/^arktsx\./, "");
    const candidates = [
      path.join(sdkRoot, "packages", name),
      path.join(sdkRoot, "packages", shortName),
      path.join(sdkRoot, "arktsx", shortName),
      path.join(path.dirname(cwd), shortName),
    ];
    for (const dir of candidates) {
      if (fs.existsSync(path.join(dir, "arkts.yml"))) {
        return { name, version, kind: "workspace", resolved: dir };
      }
    }
    return { name, version, kind: "workspace", resolved: "(unresolved)" };
  }

  // Looks like an npm-scoped package version (e.g. @koalaui/common: 1.5.0-dev...)
  if (version.includes(".") || version.includes("-dev")) {
    return { name, version, kind: "npm", resolved: `version ${version}` };
  }

  return { name, version, kind: "unknown", resolved: version };
}

export function registerDeps(program: Command): void {
  program
    .command("deps")
    .description("Show the dependency tree for the current ArkUI3 project")
    .option("--json", "Output as JSON")
    .action(async (options: { json?: boolean }) => {
      const cwd = process.cwd();
      const config = loadAppConfig(cwd);

      const dependencies = config.dependencies ?? {};
      const devDeps = config.devDependencies ?? {};

      if (
        Object.keys(dependencies).length === 0 &&
        Object.keys(devDeps).length === 0
      ) {
        Message.info("No dependencies declared in arkts.yml.");
        return;
      }

      let sdkRoot: string;
      try {
        sdkRoot = resolveSdkRoot();
      } catch (e: unknown) {
        const msg = e instanceof Error ? e.message : String(e);
        Message.warning(`SDK root not resolved: ${msg}`);
        sdkRoot = "(SDK not found)";
      }

      const deps: DepInfo[] = [];
      for (const [name, version] of Object.entries(dependencies)) {
        deps.push(resolveDependency(name, version, cwd, sdkRoot));
      }
      const devEntries: DepInfo[] = [];
      for (const [name, version] of Object.entries(devDeps)) {
        devEntries.push(resolveDependency(name, version, cwd, sdkRoot));
      }

      if (options.json) {
        const jsonOutput = {
          name: config.name,
          version: config.version,
          sdkRoot: sdkRoot !== "(SDK not found)" ? sdkRoot : null,
          dependencies: deps.map((d) => ({
            name: d.name,
            version: d.version,
            kind: d.kind,
            resolved: d.resolved,
          })),
          devDependencies: devEntries.map((d) => ({
            name: d.name,
            version: d.version,
            kind: d.kind,
            resolved: d.resolved,
          })),
        };
        console.log(JSON.stringify(jsonOutput, null, 2));
        return;
      }

      Message.blank();
      console.log(`${config.name} ${config.version}`);
      Message.blank();

      if (deps.length > 0) {
        console.log("dependencies:");
        for (let i = 0; i < deps.length; i++) {
          const d = deps[i];
          const prefix = i === deps.length - 1 ? "└──" : "├──";
          console.log(
            `  ${prefix} ${d.name}: ${d.version} → ${d.resolved}`,
          );
        }
        Message.blank();
      }

      if (devEntries.length > 0) {
        console.log("devDependencies:");
        for (let i = 0; i < devEntries.length; i++) {
          const d = devEntries[i];
          const prefix = i === devEntries.length - 1 ? "└──" : "├──";
          console.log(
            `  ${prefix} ${d.name}: ${d.version} → ${d.resolved}`,
          );
        }
        Message.blank();
      }

      if (Object.values(dependencies).includes("sdk")) {
        const sdkPkgs = discoverSdkPackages(sdkRoot);
        if (sdkPkgs.length > 0) {
          console.log(
            `SDK components (${sdkRoot}):`,
          );
          // Group by category for readability
          const framework = sdkPkgs.filter(
            (p) =>
              p.includes("ui") ||
              p.includes("framework"),
          );
          const graphics = sdkPkgs.filter(
            (p) => p.includes("graphics") || p.includes("skia"),
          );
          const system = sdkPkgs.filter(
            (p) =>
              p.includes("libc") ||
              p.includes("io") ||
              p.includes("utils"),
          );
          const net = sdkPkgs.filter(
            (p) =>
              p.includes("curl") ||
              p.includes("fetch") ||
              p.includes("http"),
          );
          const other = sdkPkgs.filter(
            (p) =>
              !framework.includes(p) &&
              !graphics.includes(p) &&
              !system.includes(p) &&
              !net.includes(p),
          );

          const printGroup = (label: string, items: string[]) => {
            if (items.length === 0) return;
            console.log(`  ${label}:`);
            for (const item of items) {
              console.log(`    - ${item}`);
            }
          };

          printGroup("Framework", framework);
          printGroup("Graphics", graphics);
          printGroup("System (libc/io)", system);
          printGroup("Networking", net);
          printGroup("Other", other);
          Message.blank();
          console.log(`  Total: ${sdkPkgs.length} package(s)`);
          Message.blank();
        }
      }
    });
}
