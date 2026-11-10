import { Command } from "commander";
import { loadAppConfig } from "../config";
import { createRunner } from "../runners";

export function registerLog(program: Command): void {
  program
    .command("log")
    .description("Show logs from the running application on a device")
    .option("-p, --platform <device>", "Target device (android|ohos|ios)", "android")
    .option("--no-follow", "Print existing logs and exit (don't follow)")
    .option("--clear", "Clear log buffer before starting")
    .option("-e, --filter <expression>", "Log filter expression (e.g. '*:E' for errors only)")
    .action(
      async (
        options: {
          platform: string;
          follow?: boolean;
          clear?: boolean;
          filter?: string;
        },
      ) => {
        const projectDir = process.cwd();
        const config = loadAppConfig(projectDir);
        const runner = createRunner(options.platform, config, projectDir);

        await runner.log({
          follow: options.follow,
          clear: options.clear,
          filter: options.filter,
        });
      },
    );
}
