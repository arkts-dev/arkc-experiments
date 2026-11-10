#!/usr/bin/env node

import { Command } from "commander";
import * as fs from "fs";
import * as path from "path";
import { registerBuild } from "./commands/build";
import { registerRun } from "./commands/run";
import { registerCreate } from "./commands/create";
import { registerLog } from "./commands/log";
import { registerDownload } from "./commands/download";
import { registerTool } from "./commands/tool";
import { registerPack } from "./commands/pack";
import { registerClean } from "./commands/clean";
import { registerTest } from "./commands/test";
import { registerDeps } from "./commands/deps";
import { getOverviewText } from "./commands/help";

function getSdkVersion(): string {
  const pkgPath = path.join(__dirname, "..", "package.json");
  return JSON.parse(fs.readFileSync(pkgPath, "utf8")).version;
}

const SDK_VERSION = getSdkVersion();

const program = new Command();

program
  .name("arkui3")
  .description("ArkUI3 SDK — build, run, and manage ArkTS applications")
  .version(SDK_VERSION, "-v, --version");

// Emit the framework overview BEFORE Commander's built-in help so the CLI
// reference (usage, options, subcommands) ends the output, right above the
// shell prompt, instead of sitting at the top above the long overview text.
// Using "before" (not "beforeAll") limits the extra text to the program
// itself, so `arkui3 build --help` and `arkui3 help build` keep Commander's
// default per-command help.
program.addHelpText("before", getOverviewText());

registerBuild(program);
registerRun(program);
registerCreate(program);
registerLog(program);
registerDownload(program);
registerPack(program);
registerTool(program);
registerClean(program);
registerTest(program);
registerDeps(program);

program.parse(process.argv);
