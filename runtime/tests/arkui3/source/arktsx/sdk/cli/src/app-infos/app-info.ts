import { Message } from "../utils/message";

export abstract class AppInfo {
  constructor(protected projectDir: string) {}

  abstract readonly platform: string;

  /** Application identifier (Android: package, OHOS: bundle, iOS: bundle). */
  abstract get packageName(): string;

  /** Entry activity / ability / scene name. */
  abstract get entryPoint(): string;

  /** Path to the built artifact (.apk / .hap / .ipa). */
  abstract get artifactPath(): string;

  /** Full path to the platform device tool (adb, hdc, …). */
  abstract toolPath(): string;

  protected info(...args: unknown[]): void {
    Message.info(`[${this.platform}] ` + args.join(" "));
  }
}
