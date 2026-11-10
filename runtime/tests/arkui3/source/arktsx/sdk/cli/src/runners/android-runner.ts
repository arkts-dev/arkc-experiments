import * as fs from "fs";
import * as os from "os";
import * as path from "path";
import { spawn } from "child_process";
import { Runner, RunnerRunOptions, RunnerLogOptions, RunnerDownloadOptions } from "./runner";
import { runCommand } from "../utils/spawn";
import { AndroidAppInfo } from "../app-infos/android-info";
import { Message } from "../utils/message";

/**
 * Native modules declared by the project's packages in `hook/build.yml` are
 * collected by the `arkts.android.app` plugin's bundle-resource task, inside the
 * Gradle build — the only place that can write into the generated source set the
 * APK actually packages (its `jniLibs/`). See `tool bundle-resource`.
 */
export class AndroidRunner extends Runner {
  private androidSdk: string;
  private _appInfo?: AndroidAppInfo;

  constructor(config: any, projectDir: string) {
    super(config, projectDir);

    this.androidSdk = resolveAndroidSdk();
    process.env.ANDROID_HOME = this.androidSdk;
    process.env.ANDROID_SDK_ROOT = this.androidSdk;

    if (!this.hasSdk()) {
      this.info("Android SDK not found at", this.androidSdk);
      this.info("  Run `arkui3 download sdk -p android --version <api>` to set it up");
    }
  }

  get name(): string {
    return "android";
  }

  private get appInfo(): AndroidAppInfo {
    if (!this._appInfo) {
      this._appInfo = new AndroidAppInfo(this.projectDir);
    }
    return this._appInfo;
  }

  /** Return true if the SDK directory exists and has platform-tools. */
  private hasSdk(): boolean {
    return fs.existsSync(path.join(this.androidSdk, "platform-tools"));
  }

  /** Exit with a helpful message if the Android SDK is not installed. */
  private ensureSdk(): void {
    if (!this.hasSdk()) {
      Message.error(`[android] Android SDK not found at ${this.androidSdk}`);
      Message.info(`  Run the following command to download and set up the SDK:`);
      console.log(`    arkui3 download sdk -p android --version <api>`);
      Message.info(`  Or set ANDROID_HOME or ANDROID_SDK_ROOT to your SDK path.`);
      process.exit(1);
    }
  }

  /** Resource generation is handled by `android-bundle-resources` inside the Gradle build. */
  async generateResources(): Promise<void> {}

  /** Compile and link directly into the Android SDK's asset directory. */
  async compile(options: RunnerRunOptions): Promise<void> {
    this.info("Installing dependencies...");
    await runCommand("node", [ this.ARKTS, "apm", "install" ], {
      cwd: this.projectDir,
      env: this.sdkEnv
    });
    this.success("Installed dependencies");
  }

  async build(options: RunnerRunOptions): Promise<void> {
    if (options.aot) {
      this.info("--aot is not implemented for android yet");
    }
    this.ensureSdk();
    const androidDir = path.join(this.projectDir, "platforms", "android");
    const gradlew = path.join(androidDir, "gradlew");

    ensureLocalProperties(this.projectDir, this.SDK_ROOT);
    this.info("Building", this.config.name, "for Android...");
    this.info("Android SDK:", this.androidSdk);

    // Map build target → gradle task. Default is apk (assembleDebug).
    const taskByTarget: Record<string, string> = {
      apk: "assembleDebug",
      aab: "bundleDebug",
    };
    const target = options.target ?? "apk";
    const task = taskByTarget[target];
    if (!task) {
      Message.error(`[android] Unknown target "${target}". Expected one of: ${Object.keys(taskByTarget).join(", ")}`);
      process.exit(1);
    }
    if (options.target) this.info("Build target:", target);

    // The ArkTS compile step happens inside Gradle (`bundle-resource` → `arkts
    // build`), so the build mode crosses into the daemon via the environment.
    // `--no-daemon` guarantees a fresh JVM that sees this value, since a warm
    // daemon does not pick up env vars set on the `gradlew` command line.
    const buildMode = options.mode ?? "debug";
    await runCommand(gradlew, ["--no-daemon", task], {
      cwd: androidDir,
      env: {
        ...process.env,
        ...this.sdkEnv,
        ANDROID_HOME: this.androidSdk,
        ARKUI3_BUILD_MODE: buildMode,
      },
    });

    this.success("Build complete");
  }

  async launch(options: RunnerRunOptions): Promise<void> {
    this.ensureSdk();
    const adbPath = this.appInfo.toolPath();

    this.info("Installing via", adbPath);
    await runCommand(adbPath, ["install", "-r", this.appInfo.artifactPath]);
    this.success("Installed");

    this.info("Launching", this.appInfo.packageName);
    await runCommand(adbPath, ["shell", "am", "start", "-n", `${this.appInfo.packageName}/${this.appInfo.entryPoint}`]);
    this.success("Launched");
  }

  async devices(options: RunnerRunOptions): Promise<void> {
    this.ensureSdk();
    await runCommand(this.appInfo.toolPath(), ["devices"]);
  }

  async log(options: RunnerLogOptions): Promise<void> {
    this.ensureSdk();
    const adbPath = this.appInfo.toolPath();

    if (options.clear) {
      this.info("Clearing logcat buffer...");
      await runCommand(adbPath, ["logcat", "-c"]);
    }

    const pkg = this.appInfo.packageName;
    this.info("Looking up PID for", pkg, "...");
    const pid = await new Promise<string | null>((resolve, reject) => {
      const proc = spawn(adbPath, ["shell", "pidof", pkg], { stdio: ["inherit", "pipe", "inherit"] });
      let output = "";
      proc.stdout!.on("data", (data: Buffer) => { output += data.toString(); });
      proc.on("close", (code) => {
        if (code !== 0) { resolve(null); return; }
        resolve(output.trim() || null);
      });
      proc.on("error", () => reject(new Error("adb: command not found")));
    });

    if (!pid) {
      Message.error(`[android] ${pkg} is not running (no PID found)`);
      Message.error(`  Make sure the app is launched on the device/emulator.`);
      process.exit(1);
    }

    this.info("Found PID", pid, "- streaming logcat...");
    if (options.filter) {
      this.info("Filter:", options.filter);
    }
    console.log("─".repeat(60));

    const logcatArgs = options.follow !== false
      ? ["logcat", "--pid=" + pid]
      : ["logcat", "-d", "--pid=" + pid];

    if (options.filter) {
      logcatArgs.push("-s", options.filter);
    }

    const logcat = spawn(adbPath, logcatArgs, { stdio: "inherit" });
    logcat.on("close", (code) => {
      if (code && code !== 0) process.exit(code);
    });
  }

  async download(resource: string, options?: RunnerDownloadOptions): Promise<void> {
    // Apply sdkRoot override if provided
    if (options?.sdkRoot) {
      this.androidSdk = path.resolve(options.sdkRoot);
      process.env.ANDROID_HOME = this.androidSdk;
      process.env.ANDROID_SDK_ROOT = this.androidSdk;
    }

    const resources = resource ? [resource] : ["tools", "sdk"];
    for (const res of resources) {
      switch (res) {
        case "tools":
          await this.ensureSdkManager();
          this.info("Command-line tools installed at",
            path.join(this.androidSdk, "cmdline-tools", "latest"));
          break;

        case "sdk": {
          await this.ensureSdkManager();
          const apiLevel = options?.version ?? resolveAndroidApiLevel(this.projectDir, this.SDK_ROOT);
          this.info("Downloading SDK platform android-" + apiLevel + "...");
          const sdkmanager = path.join(this.androidSdk, "cmdline-tools", "latest", "bin", "sdkmanager");
          await runCommand(sdkmanager, [
            "--sdk_root=" + this.androidSdk,
            `platforms;android-${apiLevel}`,
            `build-tools;${apiLevel}.0.0`,
            "platform-tools",
          ]);
          this.success("Android SDK android-" + apiLevel + " downloaded");
          break;
        }

        default:
          Message.error(`[android] Unknown resource "${res}". Supported: sdk, tools`);
          process.exit(1);
      }
    }
  }

  /** Ensure that sdkmanager (cmdline-tools) is installed at the SDK path. */
  private async ensureSdkManager(): Promise<void> {
    const sdkmanagerPath = path.join(this.androidSdk, "cmdline-tools", "latest", "bin", "sdkmanager");
    if (fs.existsSync(sdkmanagerPath)) {
      this.info("sdkmanager found at", sdkmanagerPath);
      return;
    }

    this.info("Downloading Android command-line tools...");
    fs.mkdirSync(path.join(this.androidSdk, "cmdline-tools"), { recursive: true });

    // Map Node platform name to Google's platform identifier
    const platformMap: Record<string, string> = {
      linux: "linux",
      darwin: "mac",
      win32: "win",
    };
    const plat = platformMap[process.platform] || "linux";

    /** Well-known cmdline-tools build from Google's repository. */
    const CMDLINE_TOOLS_BUILD = "14742923";
    
    const url = `https://dl.google.com/android/repository/commandlinetools-${plat}-${CMDLINE_TOOLS_BUILD}_latest.zip`;
    const tmpZip = path.join(this.androidSdk, ".cmdline-tools.zip");
    const tmpDir = path.join(this.androidSdk, ".cmdline-tools-tmp");

    try {
      // Download
      this.info("Downloading from", url);
      await runCommand("curl", ["-#Lo", tmpZip, url]);

      // Extract to temp directory
      this.info("Extracting...");
      fs.mkdirSync(tmpDir, { recursive: true });
      await runCommand("unzip", ["-q", tmpZip, "-d", tmpDir]);

      // The ZIP extracts to tmpDir/cmdline-tools/ — we need tmpDir/cmdline-tools → SDK/cmdline-tools/latest/
      const extracted = path.join(tmpDir, "cmdline-tools");
      const latestDir = path.join(this.androidSdk, "cmdline-tools", "latest");

      // Remove latest if it already exists (leftover from a previous failed attempt)
      if (fs.existsSync(latestDir)) {
        fs.rmSync(latestDir, { recursive: true, force: true });
      }

      // Rename extracted/cmdline-tools → cmdline-tools/latest
      fs.renameSync(extracted, latestDir);

      // Make sdkmanager executable
      fs.chmodSync(path.join(latestDir, "bin", "sdkmanager"), 0o755);

      this.success("Command-line tools installed");
    } finally {
      // Cleanup temp files
      try {
        if (fs.existsSync(tmpZip)) fs.rmSync(tmpZip);
        if (fs.existsSync(tmpDir)) fs.rmSync(tmpDir, { recursive: true, force: true });
      } catch {
        // ignore cleanup errors
      }
    }
  }
}

/** Resolve Android SDK path with fallback chain:
 *  1. ANDROID_HOME env var
 *  2. ANDROID_SDK_ROOT env var
 *  3. ~/Android/Sdk (default)
 */
function resolveAndroidSdk(): string {
  const fromEnv = process.env.ANDROID_HOME || process.env.ANDROID_SDK_ROOT;
  if (fromEnv) return fromEnv;
  return path.join(os.homedir(), "Android", "Sdk");
}

/** Resolve android API level from project, SDK template, or --version. */
function resolveAndroidApiLevel(projectDir: string, sdkRoot: string): string {
  // 1. Check project's app module
  const projectGradle = path.join(projectDir, "platforms", "android", "app", "build.gradle.kts");
  const fromProject = tryReadCompileSdk(projectGradle);
  if (fromProject) {
    Message.info(`[android] Detected compileSdk = ${fromProject} from project`);
    return fromProject;
  }

  // 2. Fallback to SDK android library template
  const sdkGradle = path.join(sdkRoot, "packages", "arktsx.ui", "platforms", "android", "build.gradle.kts");
  const fromSdk = tryReadCompileSdk(sdkGradle);
  if (fromSdk) {
    Message.info(`[android] Detected compileSdk = ${fromSdk} from SDK template`);
    return fromSdk;
  }

  Message.error(`[android] --version is required (no project or SDK template found with compileSdk), run:`);
  console.log(`  arkui3 download sdk -p android --version <api>`);
  process.exit(1);
}

function tryReadCompileSdk(gradlePath: string): string | null {
  if (fs.existsSync(gradlePath)) {
    const content = fs.readFileSync(gradlePath, "utf-8");
    const match = content.match(/compileSdk\s*=\s*(\d+)/);
    if (match) return match[1];
  }
  return null;
}

function ensureLocalProperties(projectDir: string, arkui3Sdk: string): void {
  const localPropsPath = path.join(projectDir, "platforms", "android", "local.properties");
  if (!fs.existsSync(localPropsPath)) {
    fs.writeFileSync(localPropsPath, `arkts.sdk=${arkui3Sdk}\n`);
  }
}
