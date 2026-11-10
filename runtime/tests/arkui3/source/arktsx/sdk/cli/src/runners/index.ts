import { AppConfig } from "../config";
import { Runner, RunnerRunOptions, BuildMode } from "./runner";
import { LinuxRunner } from "./linux-runner";
import { OhosRunner } from "./ohos-runner";
import { AndroidRunner } from "./android-runner";
import { IosRunner } from "./ios-runner";
import { MacOSRunner } from "./macos-runner";
import { Message } from "../utils/message";

type Platform = "linux" | "ohos" | "android" | "windows" | "macos" | "ios";

const RUNNERS = new Map<string, new (config: AppConfig, projectDir: string) => Runner>([
  ["linux", LinuxRunner],
  ["ohos", OhosRunner],
  ["android", AndroidRunner],
  ["ios", IosRunner],
  ["macos", MacOSRunner],
]);

/**
 * The platform built when `-p` is omitted: the host desktop platform, so
 * `arkui3 run` on a Mac builds the macOS bundle rather than the linux one
 * (which its host guard rejects). Everywhere else the historical linux
 * default stands.
 */
export function hostPlatform(): Platform {
  return process.platform === "darwin" ? "macos" : "linux";
}

export function createRunner(platform: string, config: AppConfig, projectDir: string): Runner {
  const thisRunner = RUNNERS.get(platform);

  if (!thisRunner) {
    Message.error(`Unsupported platform "${platform}". Available: ${[...RUNNERS.keys()].join(", ")}`);
    process.exit(1);
  }

  return new thisRunner(config, projectDir);
}

export { Runner, RunnerRunOptions, BuildMode, Platform };
