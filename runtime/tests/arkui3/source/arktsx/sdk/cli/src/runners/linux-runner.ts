import * as path from "path";
import * as fs from "fs";
import * as os from "os";
import { RunnerRunOptions } from "./runner";
import { DesktopRunner } from "./desktop-runner";
import { Message } from "../utils/message";
import { hostArch } from "../utils/target-arch";

export class LinuxRunner extends DesktopRunner {
  get name(): string {
    return "linux";
  }

  /**
   * The linux bundle is host-native: the host gcc/clang toolchain and ELF
   * natives. Cross-linking it from another OS is not supported, so a foreign
   * host fails here instead of in the linker.
   */
  protected checkHostPlatform(): void {
    if (process.platform !== "linux") {
      Message.error(
        `[${this.name}] linux bundles are host-native and can only be built on linux ` +
          `(current host: ${process.platform}); on this host build with '-p macos'`,
      );
      process.exit(1);
    }
  }

  /**
   * Host builds load no toolchain; another architecture picks up the app's
   * `platforms/linux/linux_<arch>.cmake`, which sets `ARKUI3_TARGET_ARCH` (the
   * generated config's `if(NOT DEFINED)` guard then keeps the host default).
   */
  protected toolchainFileFor(arch: string): string | undefined {
    if (arch === hostArch()) {
      return undefined;
    }
    const toolchain = path.join(this.cmakeDir, `linux_${arch}.cmake`);
    if (!fs.existsSync(toolchain)) {
      Message.error(
        `[${this.name}] ${path.relative(this.projectDir, toolchain)} not found — add a cross toolchain for "${arch}"`,
      );
      process.exit(1);
    }
    return toolchain;
  }

  async devices(options: RunnerRunOptions): Promise<void> {
    this.info("Linux devices:");
    this.info(`  Hostname: ${os.hostname()}`);
    this.info(`  Platform: ${os.platform()} ${os.release()}`);
    this.info(`  Architecture: ${os.arch()}`);
    this.success("The local machine is the target device.");
  }
}
