/**
 * Single source of truth for the ark_aot invocation. The runner hashes
 * ARK_AOT_FLAGS into the etsstdlib cache key, so changing a flag here
 * invalidates cached images automatically.
 */
export const ARK_AOT_FLAGS = [
  "--load-runtimes=ets",
  "--compiler-enable-fast-interop=false",
  "--compiler-ignore-failures",
] as const;

/** Kill ark_aot after this budget (ms) — a hung compiler fails the build
 * instead of blocking it forever (matches the old bundle_libs AOT path). */
export const ARK_AOT_TIMEOUT_MS = 120_000;

/** Budget for the runner's `arkui3 tool aot` self-invocations: CLI startup on
 * top of the ark_aot budget, so the inner timeout fires first and reports. */
export const ARK_AOT_CLI_TIMEOUT_MS = ARK_AOT_TIMEOUT_MS + 60_000;

export function arkAotArgs(
  etsstdlib: string,
  abc: string,
  anPath: string,
  arch?: "arm64" | "arm32",
): string[] {
  const args = [
    ...ARK_AOT_FLAGS,
    "--boot-panda-files", etsstdlib,
    "--paoc-panda-files", abc,
    "--paoc-output", anPath,
  ];
  if (arch) {
    args.push(`--compiler-cross-arch=${arch}`);
  }
  return args;
}
