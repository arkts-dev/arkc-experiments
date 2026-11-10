import { Command, Option } from "commander";
import { loadAppConfig } from "../config";
import { createRunner, BuildMode, hostPlatform } from "../runners";
import { collectTags } from "../runners/runner";
import { RunnerRunOptions } from "../runners/runner";

export function registerRun(program: Command): void {
  program
    .command("run")
    .description("Build and launch ArkUI3 application")
    .option("-p, --platform <platform>", "Target platform (linux|ohos|android|windows|macos|ios)", hostPlatform())
    .option("--headless", "Run in headless mode")
    .option("-l, --launch", "Launch app on device (requires app to be installed)")
    .option("-i, --install", "Install app on device, do not launch (ohos/android/ios)")
    .option("-u, --uninstall", "Uninstall app from device (ohos/android/ios)")
    .option("--simulator", "Launch on iOS Simulator (iOS only)")
    .addOption(new Option("--debug", "Debug build (default): keep @Debug-annotated code").conflicts("release"))
    .addOption(new Option("--release", "Release build: erase @Debug-annotated code").conflicts("debug"))
    .option("--aot", "AOT-compile the app bytecode")
    .option("--arch <arch>", "Target architecture (linux: x64|arm64; default: host)")
    .option("--tag <name>", "Build tag selecting variant native assets (repeatable, e.g. rosen)", collectTags, [])
    .action(
      async (
        options: {
          platform: string;
          headless?: boolean;
          launch?: boolean;
          install?: boolean;
          uninstall?: boolean;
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

        if (options.uninstall) {
          await runner.uninstall({});
          if (!options.install && !options.launch) return;
        }
        if (options.install) {
          await runner.install({});
          if (!options.launch) return;
        }

        // Bare `run` (no -i/-l/-u flags): compile + build + install + launch
        if (!options.install && !options.launch && !options.uninstall) {
          const opts: RunnerRunOptions = {
            headless: options.headless,
            simulator: options.simulator,
            mode,
            aot: options.aot,
            arch: options.arch,
            tags: options.tag,
          };
          await runner.generateResources();
          await runner.compile(opts);
          await runner.build(opts);
          await runner.install(opts);
          await runner.launch(opts);
          return;
        }

        // Flag-driven: only the requested step(s)
        const opts: RunnerRunOptions = {
          headless: options.headless,
          launch: options.launch,
          simulator: options.simulator,
          mode,
          aot: options.aot,
          arch: options.arch,
          tags: options.tag,
        };
        await runner.run(opts);
      },
    );
}

