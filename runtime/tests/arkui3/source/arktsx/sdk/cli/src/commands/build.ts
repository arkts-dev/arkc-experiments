import { Command, Option } from "commander";
import { loadAppConfig } from "../config";
import { createRunner, BuildMode, hostPlatform } from "../runners";
import { collectTags } from "../runners/runner";

export function registerBuild(program: Command): void {
  program
    .command("build")
    .description("Build ArkUI3 project")
    .option("-p, --platform <platform>", "Target platform (linux|ohos|android|windows|macos|ios)", hostPlatform())
    .option("-t, --target <target>", "Platform-specific build artifact (e.g. hap/app, apk/aab)")
    .option("--headless", "Run in headless mode")
    .option("--simulator", "Build for the iOS Simulator (iOS only)")
    .addOption(new Option("--debug", "Debug build (default): keep @Debug-annotated code").conflicts("release"))
    .addOption(new Option("--release", "Release build: erase @Debug-annotated code").conflicts("debug"))
    .option("--aot", "AOT-compile the app bytecode")
    .option("--arch <arch>", "Target architecture (linux: x64|arm64; default: host)")
    .option("--tag <name>", "Build tag selecting variant native assets (repeatable, e.g. rosen)", collectTags, [])
    .action(
      async (
        options: {
          platform: string;
          target?: string;
          headless?: boolean;
          simulator?: boolean;
          debug?: boolean;
          release?: boolean;
          aot?: boolean;
          arch?: string;
          tag?: string[];
        },
      ) => {
        const projectDir = process.cwd();
        const config = loadAppConfig(projectDir);
        const runner = createRunner(options.platform, config, projectDir);
        const mode: BuildMode = options.release ? "release" : "debug";
        await runner.generateResources();
        await runner.compile({ ...options, mode });

        await runner.build({
          headless: options.headless,
          simulator: options.simulator,
          target: options.target,
          aot: options.aot,
          arch: options.arch,
          tags: options.tag,
        });
      },
    );
}
