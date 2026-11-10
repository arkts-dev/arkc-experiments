import * as fs from "fs";
import * as path from "path";
import { runCommand } from "./spawn";
import { resolveSdkRoot } from "./sdkRoot";

/**
 * Locate the resource-plugin CLI entry (`dist/cli.js`). It ships under
 * `<SDK_ROOT>/arktsx/tools/` in the packaged SDK, but lives at
 * `<repo>/arktsx/tools/` when running from a source checkout.
 */
export function resolveResourcePluginCli(): string {
  const sdkRoot = resolveSdkRoot();
  // Packaged SDK: <SDK_ROOT>/arktsx/tools/resource-plugin/dist/cli.js
  const packaged = path.join(sdkRoot, "arktsx", "tools", "resource-plugin", "dist", "cli.js");
  if (fs.existsSync(packaged)) {
    return packaged;
  }
  // Source checkout from arktsx/sdk/: sdkRoot = arktsx/sdk, so ../tools/ = arktsx/tools/
  const sourceCheckout = path.join(sdkRoot, "..", "tools", "resource-plugin", "dist", "cli.js");
  if (fs.existsSync(sourceCheckout)) {
    return sourceCheckout;
  }
  // CI SDK packaging: sdkRoot = arkui3-sdk-linux-x64, repo is at ../, so ../arktsx/tools/
  const ciFallback = path.join(sdkRoot, "..", "arktsx", "tools", "resource-plugin", "dist", "cli.js");
  if (fs.existsSync(ciFallback)) {
    return ciFallback;
  }
  throw new Error(
    `resource-plugin CLI not found. Tried:\n  ${packaged}\n  ${sourceCheckout}\n  ${ciFallback}`
  );
}

export interface ResourceManifestOptions {
  /** Absolute path to write resources-manifest.txt. */
  out: string;
  /** Declared asset paths (from arkts.yml `assets`), used to filter the manifest. */
  assets: string[];
}

/**
 * Run resource-plugin to generate `resources.ets` (compile-time resource
 * accessors). When `manifest` is provided, additionally generate
 * `resources-manifest.txt` — the Android asset listing consumed by
 * `AssetLoader.cpp`.
 */
export async function generateArktsResources(
  projectDir: string,
  manifest?: ResourceManifestOptions,
): Promise<void> {
  const args = ["-i", "assets", "-o", "lib/res", "-l", "default", "--locales", "default,en-US"];
  if (manifest) {
    args.push("--assets", manifest.assets.join(","), "--manifest", manifest.out);
  }
  await runCommand(process.execPath, [resolveResourcePluginCli(), ...args], { cwd: projectDir });
}
