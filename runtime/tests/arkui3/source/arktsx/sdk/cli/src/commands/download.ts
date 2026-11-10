import { Command } from "commander";
import * as fs from "fs";
import * as path from "path";
import { loadAppConfig } from "../config";
import { createRunner } from "../runners";

export function registerDownload(program: Command): void {
  program
    .command("download")
    .description("Download platform dependencies (SDK, command-line tools)")
    .argument("[resource]", "Resource to download (sdk, tools). When omitted, downloads all platform dependencies.")
    .option("-p, --platform <device>", "Target platform (android|ohos)", "android")
    .option("-v, --version <version>", "SDK version (e.g. 35 for Android API)")
    .option("--sdk-root <path>", "SDK root path (default: ~/Android/Sdk for Android)")
    .action(
      async (
        resource: string | undefined,
        options: {
          platform: string;
          version?: string;
          sdkRoot?: string;
        },
      ) => {
        const projectDir = process.cwd();
        // Config is optional for download — use a minimal one if arkts.yml missing
        const configPath = path.join(projectDir, "arkts.yml");
        const config = fs.existsSync(configPath)
          ? loadAppConfig(projectDir)
          : { name: "app", version: "0.0.1" };

        const runner = createRunner(options.platform, config as any, projectDir);
        await runner.download(resource ?? "", { version: options.version, sdkRoot: options.sdkRoot });
      },
    );
}
