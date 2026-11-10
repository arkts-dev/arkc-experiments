import * as fs from "fs";
import * as path from "path";
import { AppInfo } from "./app-info";
import { Message } from "../utils/message";

export class OhosAppInfo extends AppInfo {
  readonly platform = "ohos";

  get packageName(): string {
    return this._packageName;
  }

  get entryPoint(): string {
    return this._entryPoint;
  }

  get artifactPath(): string {
    return path.join(this.projectDir, "platforms", "ohos", "entry/build/default/outputs/default/entry-default.hap");
  }

  toolPath(): string {
    const sdk = process.env.OHOS_SDK_HOME;
    if (!sdk) {
      Message.error("OHOS_SDK_HOME environment variable is not set");
      process.exit(1);
    }
    return path.join(sdk, "toolchains", "hdc");
  }

  private _packageName: string;
  private _entryPoint: string;

  constructor(projectDir: string) {
    super(projectDir);
    const moduleJson = path.join(projectDir, "platforms", "ohos", "entry", "src", "main", "module.json5");
    const content = fs.readFileSync(moduleJson, "utf-8");

    const bundleMatch = content.match(/bundleName["']?\s*:\s*["']([^"']+)["']/);
    if (!bundleMatch) throw new Error("bundleName not found in module.json5");
    this._packageName = bundleMatch[1];

    const abilityMatch = content.match(/mainAbility["']?\s*:\s*["']([^"']+)["']/);
    this._entryPoint = abilityMatch?.[1] ?? "MainAbility";
  }
}
