import { AppInfo } from "./app-info";
import { AndroidAppInfo } from "./android-info";
import { OhosAppInfo } from "./ohos-info";
import { IosAppInfo } from "./ios-info";

const INFOS = new Map<string, new (projectDir: string) => AppInfo>([
  ["android", AndroidAppInfo],
  ["ohos", OhosAppInfo],
  ["ios", IosAppInfo],
]);

export function createAppInfo(platform: string, projectDir: string): AppInfo {
  const theInfo = INFOS.get(platform);
  if (!theInfo) {
    throw new Error(`unsupported platform: ${platform}`);
  }
  return new theInfo(projectDir);
}

export { AppInfo } from "./app-info";