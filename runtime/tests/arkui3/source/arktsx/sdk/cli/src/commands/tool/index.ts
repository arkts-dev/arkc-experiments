import { Command } from "commander";
import { registerAot } from "./aot";
import { registerAssemble } from "./assemble";
import { registerBundleResource } from "./bundle-resource";
import { registerGeneratePlugins } from "./generate-plugins";

/**
 * Registers the `tool` parent command — an aggregation point for small
 * single-purpose utilities that don't warrant a top-level subcommand.
 *
 * `arkui3 tool` with no subcommand prints help and exits non-zero
 * (Commander's default behavior for parent commands with no action).
 */
export function registerTool(program: Command): void {
  const tool = program
    .command("tool")
    .description("Aggregation of small single-purpose utilities");

  registerAot(tool);
  registerAssemble(tool);
  registerBundleResource(tool);
  registerGeneratePlugins(tool);
}
