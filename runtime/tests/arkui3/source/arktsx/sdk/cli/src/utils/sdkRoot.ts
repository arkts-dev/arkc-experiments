import * as fs from "fs";
import * as path from "path";

export function resolveSdkRoot(): string {
  const sdkMarkers = [
    "bin/arkui3",
  ]
  let cur: string = fs.realpathSync(__dirname);
  while (true) {
    if (sdkMarkers.some(marker => fs.existsSync(path.join(cur, marker)))) {
      return cur;
    }
    const next = path.dirname(cur);
    if (next === cur) throw new Error("Could not find SDK root (bin/arkui3 not found)");
    cur = next;
  }
}

/**
 * Resolve the panda SDK root: `$PANDA_SDK_PATH` if set, else the first of
 * `<sdk>/node_modules/@panda/sdk` (standalone SDK layout) or
 * `<workspace>/node_modules/@panda/sdk` (in-repo layout, where the SDK root is
 * `arktsx/sdk`) that exists. When nothing is found, the first candidate is
 * returned so the caller can report the precise missing `ark_aot` path.
 */
export function resolvePandaSdk(): string {
  if (process.env.PANDA_SDK_PATH) return process.env.PANDA_SDK_PATH;
  const sdkRoot = resolveSdkRoot();
  const candidates = [
    path.join(sdkRoot, "node_modules", "@panda", "sdk"),
    path.join(sdkRoot, "..", "..", "node_modules", "@panda", "sdk"),
  ];
  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) return candidate;
  }
  return candidates[0];
}