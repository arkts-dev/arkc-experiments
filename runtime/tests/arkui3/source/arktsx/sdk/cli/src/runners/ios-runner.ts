import * as path from "path";
import * as fs from "fs";
import { execSync } from "child_process";
import { Runner, RunnerRunOptions, RunnerLogOptions } from "./runner";
import { runCommand } from "../utils/spawn";
import { createAppInfo } from "../app-infos";
import { collectHookAssets } from "../utils/hook-assets";
import { readIosAppName, writeIosGlue } from "../utils/ios-glue";

/**
 * iOS native modules declared in `hook/build.yml` are staged into
 * `platforms/ios/build/<sdk>/native_assets/` with fail-fast collection, then
 * the per-build glue (`platforms/ios/Generated/`) is written for the checked-in
 * `Runner.xcodeproj`, which the CLI builds with a single `xcodebuild`
 * invocation. Apps that have not migrated yet still run their legacy
 * `platforms/ios/build.sh` (xcodegen).
 */
export class IosRunner extends Runner {
  get name(): string {
    return "ios";
  }

  private get iosDir(): string {
    return path.join(this.projectDir, "platforms", "ios");
  }

  private get abcOut(): string {
    // Stable artifact location via `arkts build -o` — .arkts_tool/ is
    // internal toolchain cache and may change between toolchain versions.
    return path.join(this.projectDir, "build", "ios", this.config.name + ".abc");
  }

  get sdkEnv(): NodeJS.ProcessEnv {
    // An assembled SDK bundles the panda toolchain under the SDK root; a git
    // checkout keeps it hoisted at the repo root, two levels above the SDK
    // sources. Prefer the assembled layout, fall back to the checkout one.
    const sdkLayout = path.resolve(this.SDK_ROOT, "node_modules", "@panda", "sdk-darwin");
    const repoLayout = path.resolve(this.SDK_ROOT, "..", "..", "node_modules", "@panda", "sdk-darwin");
    const pandaSdkPath = process.env.PANDA_SDK_PATH
      ? process.env.PANDA_SDK_PATH
      : (fs.existsSync(sdkLayout) ? sdkLayout : repoLayout);

    return {
      ...process.env,
      ARKUI3_SDK_ROOT: this.SDK_ROOT,
      PANDA_SDK_PATH: pandaSdkPath,
    };
  }

  async compile(options: RunnerRunOptions): Promise<void> {
    this.info("Compiling .ets → .abc ...");

    // Toolchain 10024 retired the `ios` platform id. `.abc` is compiled per
    // SDK, so the device and simulator builds select their own platform.
    const platform = options.simulator ? "darwin-ios-simulator" : "darwin-ios";

    const outDir = path.dirname(this.abcOut);
    fs.mkdirSync(outDir, { recursive: true });

    await runCommand("node", [
      this.ARKTS, "build", "--platform", platform, "-o", this.abcOut,
      ...(options.mode === "release" ? ["--release"] : []),
    ], {
      cwd: this.projectDir,
      env: this.sdkEnv,
    });

    this.success("Compilation complete");
  }

  async build(options: RunnerRunOptions): Promise<void> {
    if (options.aot) {
      const aotDir = await this.aotCompile(this.abcOut, "arm64");
      this.info(`AOT images left in ${aotDir} — bundling into the artifact is not implemented for ios`);
    }

    const sdk = options.simulator ? "iphonesimulator" : "iphoneos";

    // Native modules declared in `hook/build.yml` land here for the generated
    // embedding step; a missing one is a hard error, not a warning: the bundle
    // being built cannot satisfy the runtime loader without it.
    const nativeAssetsDir = path.join(this.iosDir, "build", sdk, "native_assets");
    await collectHookAssets({
      projectDir: this.projectDir,
      arktsCommand: ["node", this.ARKTS],
      os: options.simulator ? "darwin-ios-simulator" : "darwin-ios",
      arch: "arm64",
      tags: options.tags,
      destDir: nativeAssetsDir,
      env: this.sdkEnv,
      failOnMissing: true,
    });
    this.info(`Native assets staged in ${nativeAssetsDir}`);

    const appInfo = createAppInfo("ios", this.projectDir);
    const appName = readIosAppName(this.projectDir);

    // Everything app- and SDK-specific lives in the generated glue: the Runner
    // project itself is fixed, and comes with the app or the SDK template.
    const glue = writeIosGlue({
      projectDir: this.projectDir,
      sdkRoot: this.SDK_ROOT,
      simulator: options.simulator === true,
      appName,
      bundleId: appInfo.packageName,
    });
    this.info(
      `Generated ${path.relative(this.projectDir, glue.generatedDir)}` +
        ` (${glue.hookAssets.length} hook assets)`,
    );

    if (fs.existsSync(path.join(this.iosDir, "Runner.xcodeproj"))) {
      await this.xcodebuild(options, appName, appInfo.packageName);
      this.success("Build complete");
      return;
    }

    // Dual support while apps migrate: an app that has not adopted the Runner
    // keeps using its xcodegen project through the legacy build script.
    const buildScript = path.join(this.iosDir, "build.sh");
    if (fs.existsSync(buildScript)) {
      this.info("platforms/ios/Runner.xcodeproj not found — using the legacy platforms/ios/build.sh");
      this.info("Building", this.config.name, "for iOS...");
      if (options.headless) {
        this.info("Headless mode enabled");
      }
      await runCommand("bash", [buildScript, sdk, "Debug"], {
        cwd: this.iosDir,
        env: { ...process.env, ...this.sdkEnv },
      });
      this.success("Build complete");
      return;
    }

    throw new Error(
      `[ios] neither platforms/ios/Runner.xcodeproj nor platforms/ios/build.sh exists in ${this.projectDir}\n` +
        "  re-create the app from the current template (arkui3 create) to get the checked-in Runner project",
    );
  }

  /**
   * One `xcodebuild` invocation for the checked-in Runner project. Device
   * builds need provisioning: the team is detected the way the legacy build.sh
   * did (Xcode's cached personal team, then the first Apple Development
   * identity), and a connected device selects the destination.
   */
  private async xcodebuild(options: RunnerRunOptions, appName: string, bundleId: string): Promise<void> {
    const sdk = options.simulator ? "iphonesimulator" : "iphoneos";
    const args = [
      "-project", "Runner.xcodeproj",
      "-scheme", "Runner",
      "-sdk", sdk,
      "-configuration", "Debug",
      "-derivedDataPath", path.join("build", "DerivedData"),
      `PRODUCT_NAME=${appName}`,
      `PRODUCT_BUNDLE_IDENTIFIER=${bundleId}`,
    ];

    if (!options.simulator) {
      args.push("-allowProvisioningUpdates", "-allowProvisioningDeviceRegistration");
      const team = this.detectDevelopmentTeam();
      if (team) {
        args.push(`DEVELOPMENT_TEAM=${team}`);
        this.info(`Signing team: ${team}`);
      } else {
        this.info("Signing team: automatic");
      }
      const device = this.detectConnectedDevice();
      if (device) {
        args.push("-destination", `platform=iOS,id=${device}`);
        this.info(`Device: ${device}`);
      }
    }

    // A failed or interrupted earlier build can leave an `.app` the next build
    // does not overwrite (e.g. after PRODUCT_NAME changed); the launcher and
    // the acceptance check pick the first one they find. Drop them first.
    const productDir = path.join(this.iosDir, "build", `Debug-${sdk}`);
    try {
      for (const entry of fs.readdirSync(productDir, { withFileTypes: true })) {
        if (entry.isDirectory() && entry.name.endsWith(".app")) {
          fs.rmSync(path.join(productDir, entry.name), { recursive: true, force: true });
        }
      }
    } catch {
      // no product directory yet — the first build creates it
    }

    this.info("Building", appName, "for iOS...");
    if (options.headless) {
      this.info("Headless mode enabled");
    }

    await runCommand("xcodebuild", args, {
      cwd: this.iosDir,
      env: { ...process.env, ...this.sdkEnv },
    });
  }

  /**
   * Development team for device signing. `$DEVELOPMENT_TEAM` wins, then Xcode's
   * cached personal team, then the team of the first Apple Development
   * certificate — the same order as `platforms/ios/build.sh` used.
   */
  private detectDevelopmentTeam(): string | undefined {
    if (process.env.DEVELOPMENT_TEAM) return process.env.DEVELOPMENT_TEAM;
    try {
      const out = execSync("defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier 2>/dev/null", {
        encoding: "utf8",
      });
      const match = out.match(/teamID\s*=\s*"?([A-Z0-9]+)"?;/);
      if (match) return match[1];
    } catch { /* no cached team */ }
    try {
      const out = execSync("security find-identity -v -p codesigning 2>/dev/null", { encoding: "utf8" });
      const line = out.split("\n").find((l) => l.includes("Apple Development"));
      const match = line?.match(/\(([A-Z0-9]+)\)\s*$/);
      if (match) return match[1];
    } catch { /* no signing identity */ }
    return undefined;
  }

  /** UDID of a connected iOS device, when `xctrace` reports one. */
  private detectConnectedDevice(): string | undefined {
    try {
      const out = execSync("xcrun xctrace list devices 2>/dev/null", { encoding: "utf8" });
      const match = out.match(/\(([0-9A-F]{8}-[0-9A-F]{16})\)/);
      if (match) return match[1];
    } catch { /* no devices */ }
    return undefined;
  }

  async install(options: RunnerRunOptions): Promise<void> {
    this.info("[ios]", "install not yet supported");
  }

  async uninstall(options: RunnerRunOptions): Promise<void> {
    this.info("[ios]", "uninstall not yet supported");
  }

  async launch(options: RunnerRunOptions): Promise<void> {
    const sdk = options.simulator ? "iphonesimulator" : "iphoneos";

    if (sdk === "iphoneos") {
      this.info("Launching on iOS device...");

      const appPath = this.findApp("Debug-iphoneos");
      if (!appPath) {
        this.info("No .app found. Build may have failed.");
        return;
      }

      // Install to connected device via devicectl
      this.info("Installing to device...");
      // Auto-detect available device via idevice_id (only returns ready devices)
      let devId = "";
      try {
        const { execSync } = await import("child_process");
        const out = execSync("idevice_id -l 2>/dev/null", { encoding: "utf8" });
        devId = out.trim().split('\n')[0];
      } catch {}
      if (!devId) {
        this.info("No connected device found, skipping install.");
        return;
      }
      this.info(`Device: ${devId}`);
      await runCommand("xcrun", ["devicectl", "device", "install", "app", "--device", devId, appPath]);
      this.success("Installed to device");
      return;
    }

    // Simulator path
    this.info("Launching on iOS Simulator...");

    await this.ensureSimulatorBooted();

    const appPath = this.findApp("Debug-iphonesimulator");
    if (!appPath) {
      this.info("No .app found. Build may have failed.");
      return;
    }

    const appInfo = createAppInfo("ios", this.projectDir);

    this.info(`Installing ${appInfo.packageName}...`);
    await runCommand("xcrun", ["simctl", "install", "booted", appPath]);

    this.info("Launching...");
    await runCommand("xcrun", ["simctl", "launch", "booted", appInfo.packageName]);

    this.success("Launched on simulator");
  }

  async devices(options: RunnerRunOptions): Promise<void> {
    this.info("iOS Simulators:");
    await runCommand("xcrun", ["simctl", "list", "devices", "available", "iPhone"]);

    this.info("");
    this.info("Connected devices:");
    try {
      await runCommand("xcrun", ["xctrace", "list", "devices"]);
    } catch {
      this.info("  (no devices or xctrace unavailable)");
    }
  }

  async log(options: RunnerLogOptions): Promise<void> {
    if (options.clear) {
      this.info("(log clear not supported on iOS)");
      return;
    }

    this.info("Streaming system logs for app (Ctrl+C to stop)...");
    try {
      // Try simulator first
      await runCommand("xcrun", [
        "simctl", "spawn", "booted",
        "log", "stream", "--level", "debug",
        "--predicate", `processImagePath contains "${this.config.name}"`,
      ]);
    } catch {
      this.info("No booted simulator, trying device logs...");
      await runCommand("idevicesyslog", []);
    }
  }

  // -- Private helpers --

  private findApp(configDir: string): string | null {
    const buildDir = path.join(this.iosDir, "build", configDir);
    if (!fs.existsSync(buildDir)) return null;

    // Search for .app bundle
    const searchApp = (dir: string): string | null => {
      const entries = fs.readdirSync(dir, { withFileTypes: true });
      for (const e of entries) {
        if (e.isDirectory() && e.name.endsWith(".app")) {
          return path.join(dir, e.name);
        }
      }
      return null;
    };
    return searchApp(buildDir);
  }

  private async ensureSimulatorBooted(): Promise<void> {
    const { execSync } = await import("child_process");
    try {
      const booted = execSync("xcrun simctl list devices booted 2>/dev/null", { encoding: "utf8" });
      if (booted.includes("iPhone")) return;
    } catch { /* continue */ }

    // Find an available iPhone simulator
    try {
      const list = execSync("xcrun simctl list devices available iPhone 2>/dev/null", { encoding: "utf8" });
      const match = list.match(/\(([A-F0-9-]{36})\)/);
      if (match) {
        const udid = match[1];
        this.info("Booting simulator...");
        execSync(`xcrun simctl boot ${udid}`, { stdio: "pipe" });
        // Open Simulator.app to make it visible
        execSync("open -a Simulator 2>/dev/null || true", { stdio: "pipe" });
        this.info("Waiting for simulator to boot...");
        await new Promise(resolve => setTimeout(resolve, 8000));
        return;
      }
    } catch {
      this.info("  Could not boot simulator automatically");
    }
  }
}
