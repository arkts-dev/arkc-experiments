import * as os from "os";
import * as path from "path";
import * as fs from "fs";
import { RunnerRunOptions } from "./runner";
import { DesktopRunner } from "./desktop-runner";
import { Message } from "../utils/message";
import { hostArch } from "../utils/target-arch";

export class MacOSRunner extends DesktopRunner {
  get name(): string {
    return "macos";
  }

  /**
   * The Panda SDK splits its macOS host tools into `@panda/sdk-darwin`; point
   * the toolchain at it so it finds `macos_arm64_host_tools` (dist SDKs ship no
   * `@panda/sdk` slice; in-repo the postinstall symlink is only a dev
   * convenience). The package lives next to the SDK root in dist layouts and
   * under the workspace root in the repo, so both are probed — a missing
   * candidate must not be exported, or the toolchain looks for `ark_link` in a
   * directory that does not exist.
   */
  private get darwinPandaSdk(): string | undefined {
    const candidates = [
      path.join(this.SDK_ROOT, "node_modules", "@panda", "sdk-darwin"),
      path.resolve(this.SDK_ROOT, "..", "..", "node_modules", "@panda", "sdk-darwin"),
    ];
    return candidates.find((candidate) => fs.existsSync(candidate));
  }

  get sdkEnv(): NodeJS.ProcessEnv {
    const env = super.sdkEnv;
    if (process.env.PANDA_SDK_PATH === undefined) {
      const darwinSdk = this.darwinPandaSdk;
      if (darwinSdk !== undefined) {
        env.PANDA_SDK_PATH = darwinSdk;
      }
    }
    return env;
  }

  /**
   * The macOS bundle is host-native: Apple clang and Mach-O natives, resolved
   * through `@panda/sdk-darwin`. Only a macOS host can produce it.
   */
  protected checkHostPlatform(): void {
    if (process.platform !== "darwin") {
      Message.error(
        `[${this.name}] macOS bundles are host-native and can only be built on macOS ` +
          `(current host: ${process.platform}); build the host desktop platform instead`,
      );
      process.exit(1);
    }
  }

  /**
   * macOS bundles are arm64-only today: the darwin Panda SDK ships just the
   * `macos_arm64_host_tools` slice and the in-repo native modules are built
   * for arm64. An `--arch x64` needs that slice plus a `macos_x64.cmake`
   * toolchain (and per-arch natives) — add it here when they exist.
   */
  protected toolchainFileFor(arch: string): string | undefined {
    if (arch !== hostArch()) {
      Message.error(
        `[${this.name}] --arch ${arch} is not supported yet: the Panda SDK ships macos_arm64_host_tools ` +
          `only and native modules are arm64 (host ${hostArch()}); see macOS_Support.md`,
      );
      process.exit(1);
    }
    return undefined;
  }

  async devices(options: RunnerRunOptions): Promise<void> {
    this.info("macOS devices:");
    this.info(`  Hostname: ${os.hostname()}`);
    this.info(`  Platform: ${os.platform()} ${os.release()}`);
    this.info(`  Architecture: ${os.arch()}`);
    this.success("The local machine is the target device.");
  }
}
