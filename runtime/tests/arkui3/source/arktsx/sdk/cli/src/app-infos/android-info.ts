import * as fs from "fs";
import * as path from "path";
import { AppInfo } from "./app-info";
import { Message } from "../utils/message";

export class AndroidAppInfo extends AppInfo {
  readonly platform = "android";

  get packageName(): string {
    return this._packageName;
  }

  get entryPoint(): string {
    return this._entryPoint;
  }

  get artifactPath(): string {
    return path.join(this.projectDir, "platforms", "android", "app/build/outputs/apk/debug/app-debug.apk");
  }

  toolPath(): string {
    const sdk = process.env.ANDROID_HOME;
    if (!sdk) {
      Message.error("ANDROID_HOME environment variable is not set");
      process.exit(1);
    }
    return path.join(sdk, "platform-tools", "adb");
  }

  private _packageName: string;
  private _entryPoint: string;

  constructor(projectDir: string) {
    super(projectDir);
    const androidDir = path.join(projectDir, "platforms", "android");

    // Support both Groovy (.gradle) and Kotlin DSL (.gradle.kts)
    const buildGradle =
      [path.join(androidDir, "app", "build.gradle.kts"),
       path.join(androidDir, "app", "build.gradle")]
        .find(f => fs.existsSync(f))!;
    const gradleContent = fs.readFileSync(buildGradle, "utf-8");
    const pkg =
      extractValue(gradleContent,
        /applicationId\s*=\s*"([^"]+)"/,
        /applicationId\s+'([^']+)'/,
        /applicationId\s+"([^"]+)"/) ??
      extractValue(gradleContent,
        /namespace\s*=\s*"([^"]+)"/,
        /namespace\s+'([^']+)'/,
        /namespace\s+"([^"]+)"/);

    if (!pkg) {
      throw new Error("applicationId not found in app/build.gradle");
    }
    this._packageName = pkg;

    const manifestPath = path.join(androidDir, "app", "src", "main", "AndroidManifest.xml");
    const xml = fs.readFileSync(manifestPath, "utf-8");
    const activityMatch = xml.match(
      /<activity\s+android:name="([^"]+)"[\s\S]*?<intent-filter>[\s\S]*?android\.intent\.action\.MAIN[\s\S]*?android\.intent\.category\.LAUNCHER[\s\S]*?<\/intent-filter>/,
    );

    if (!activityMatch) {
      throw new Error("launcher activity not found in AndroidManifest.xml");
    }

    const activity = activityMatch[1];
    this._entryPoint = activity.startsWith(".") ? pkg + activity : activity;
  }
}

function extractValue(content: string, ...patterns: RegExp[]): string | null {
  for (const re of patterns) {
    const match = content.match(re);
    if (match) return match[1].trim();
  }
  return null;
}
