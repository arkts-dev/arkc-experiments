import * as fs from "fs";
import * as path from "path";
import { AppInfo } from "./app-info";
import { readIosAppName } from "../utils/ios-glue";

export class IosAppInfo extends AppInfo {
  readonly platform = "ios";

  get packageName(): string {
    return this._packageName;
  }

  get entryPoint(): string {
    return this._entryPoint;
  }

  get artifactPath(): string {
    // The Runner's product name comes from the app's Info.plist now that the
    // per-app project.yml is gone; the directory name is the fallback.
    const appName = readIosAppName(this.projectDir);
    return path.join(this.projectDir, "platforms", "ios", "build", "Release-iphoneos", `${appName}.ipa`);
  }

  toolPath(): string {
    return "xcrun";
  }

  private _packageName: string;
  private _entryPoint: string;

  constructor(projectDir: string) {
    super(projectDir);
    // Read from Resources/Info.plist (Xcode INFOPLIST_FILE location)
    const plistPath = path.join(projectDir, "platforms", "ios", "Resources", "Info.plist");
    const content = fs.readFileSync(plistPath, "utf-8");

    const bundleMatch = content.match(/<key>CFBundleIdentifier<\/key>\s*<string>([^<]+)<\/string>/);
    if (!bundleMatch) throw new Error("CFBundleIdentifier not found in Info.plist");
    this._packageName = bundleMatch[1];

    this._entryPoint = "Main";
  }
}
