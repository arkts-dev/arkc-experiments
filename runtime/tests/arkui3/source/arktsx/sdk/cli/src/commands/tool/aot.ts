import { Command } from "commander";
import * as fs from "fs";
import * as path from "path";
import { runCommand } from "../../utils/spawn";
import { resolvePandaSdk } from "../../utils/sdkRoot";
import { Message } from "../../utils/message";
import { arkAotArgs, ARK_AOT_TIMEOUT_MS } from "../../utils/ark-aot";

/**
 * AOT-compile a single `.abc` file into a `.an` AOT image.
 *
 * Runs the host `ark_aot` from the panda SDK; `etsstdlib.abc` is the boot
 * classpath. `arch` cross-compiles for a device target (`arm64`/`arm32`);
 * omitting it compiles for the host arch. Returns the path to the produced
 * `.an`, or an empty string when AOT produced no output (compile failures are
 * non-fatal via `--compiler-ignore-failures`).
 */
async function aotCompile(
  abc: string,
  outputName: string,
  outputDir: string,
  pandaSdk: string,
  arch?: "arm64" | "arm32",
): Promise<string> {
  const aotBin = path.join(pandaSdk, "linux_host_tools", "bin", "ark_aot");
  const aotLibDir = path.join(pandaSdk, "linux_host_tools", "lib");
  const etsstdlib = path.join(pandaSdk, "ets", "etsstdlib.abc");

  if (!fs.existsSync(aotBin)) {
    throw new Error(`ark_aot not found at ${aotBin}`);
  }

  fs.mkdirSync(outputDir, { recursive: true });
  const anPath = path.join(outputDir, `${outputName}.an`);

  const args = arkAotArgs(etsstdlib, abc, anPath, arch);

  await runCommand(aotBin, args, {
    cwd: outputDir,
    env: { ...process.env, LD_LIBRARY_PATH: aotLibDir },
    timeout: ARK_AOT_TIMEOUT_MS,
  });

  if (!fs.existsSync(anPath)) {
    return "";
  }
  return anPath;
}

/**
 * Registers `arkui3 tool aot <abc...> -o <dir> [--arch <arch>]`.
 *
 * AOT-compiles one or more `.abc` files into `.an` images in the output
 * directory, using the host `ark_aot` from the panda SDK. `--arch`
 * cross-compiles for a device target (`arm64`/`arm32`); omitting it compiles
 * for the host arch. How the `.an` is bundled into a platform artifact stays
 * in the runners — this command only produces the images (e.g. the OHOS
 * runner's `.an` → `.an.so` bundling is not replicated here).
 *
 * Per file, compile failures are non-fatal (ark_aot runs with
 * `--compiler-ignore-failures`): a file that produced no `.an` is reported and
 * skipped, and the command still exits 0. Structural errors (missing input
 * file, missing ark_aot, ark_aot exiting non-zero) fail the command.
 */
export function registerAot(parent: Command): void {
  parent
    .command("aot")
    .description("AOT-compile .abc files into .an images")
    .argument("<abc...>", "Input .abc files")
    .requiredOption("-o, --output <dir>", "Directory to write the .an files into")
    .option("--arch <arch>", "Cross-compile for a device arch (arm64|arm32); omit for host arch")
    .option("--panda-sdk <path>", "Panda SDK root (default: $PANDA_SDK_PATH or <sdk>/node_modules/@panda/sdk)")
    .action(async (abcs: string[], options: { output: string; arch?: string; pandaSdk?: string }) => {
      if (options.arch && options.arch !== "arm64" && options.arch !== "arm32") {
        Message.error(`aot: invalid --arch "${options.arch}" (expected arm64 or arm32)`);
        process.exit(1);
      }

      const pandaSdk = options.pandaSdk || resolvePandaSdk();

      let produced = 0;
      for (const abc of abcs) {
        const abs = path.resolve(abc);
        if (!fs.existsSync(abs)) {
          Message.error(`aot: input file not found: ${abc}`);
          process.exit(1);
        }
        const name = path.basename(abs, path.extname(abs));
        let an: string;
        try {
          an = await aotCompile(abs, name, options.output, pandaSdk, options.arch as "arm64" | "arm32" | undefined);
        } catch (e) {
          Message.error(`aot: ark_aot failed on ${abc}: ${e instanceof Error ? e.message : String(e)}`);
          process.exit(1);
        }
        if (an) {
          produced++;
        } else {
          Message.info(`  ${name}.abc produced no .an (compile failures ignored)`);
        }
      }

      Message.success(`aot: produced ${produced}/${abcs.length} .an files in ${options.output}`);
    });
}
