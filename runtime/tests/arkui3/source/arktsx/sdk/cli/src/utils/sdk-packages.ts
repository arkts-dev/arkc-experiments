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

import * as fs from "fs";
import * as path from "path";
import { Message } from "./message";

/** Discover SDK package names from the installed SDK. */
export function discoverSdkPackages(sdkRoot: string): string[] {
  const aliasesPath = path.join(sdkRoot, "packages", "aliases.json");
  if (fs.existsSync(aliasesPath)) {
    try {
      const aliases = JSON.parse(fs.readFileSync(aliasesPath, "utf8"));
      if (Array.isArray(aliases.arkui3)) return aliases.arkui3;
    } catch (e: unknown) {
      const msg = e instanceof Error ? e.message : String(e);
      Message.warning(`Malformed aliases.json, falling back to .abc listing: ${msg}`);
    }
  }

  const packagesDir = path.join(sdkRoot, "arktsx", ".packages");
  if (fs.existsSync(packagesDir)) {
    try {
      return fs
        .readdirSync(packagesDir)
        .filter((f) => f.endsWith(".abc"))
        .map((f) => f.replace(/\.abc$/, ""))
        .sort();
    } catch (e: unknown) {
      const msg = e instanceof Error ? e.message : String(e);
      Message.warning(`Cannot read SDK packages directory: ${msg}`);
    }
  }

  return [];
}
