import * as fs from "fs";
import * as path from "path";
import * as yaml from "js-yaml";
import { Message } from "./utils/message";

export interface AppConfig {
  name: string;
  version: string;
  description?: string;
  dependencies?: Record<string, string>;
  devDependencies?: Record<string, string>;
  targets?: Record<string, unknown>;
  assets?: string[];
  assetsByPlatform?: Record<string, string[]>;
}

export function loadAppConfig(dir: string = process.cwd()): AppConfig {
  const yamlPath = path.join(dir, "arkts.yml");

  if (!fs.existsSync(yamlPath)) {
    Message.error("arkts.yml not found in " + dir);
    process.exit(1);
  }

  const raw = fs.readFileSync(yamlPath, "utf-8");
  return yaml.load(raw) as AppConfig;
}
