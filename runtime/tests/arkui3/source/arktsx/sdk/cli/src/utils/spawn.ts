import { spawn, SpawnOptions, StdioOptions } from "child_process";
import { Message } from "./message";

export interface RunCommandOptions extends SpawnOptions {
  /** Kill the process after this many milliseconds; a hang rejects the promise. */
  timeout?: number;
}

/** Spawn, wait for exit, and resolve with the accumulated stdout. */
function spawnAndWait(
  cmd: string,
  args: string[],
  stdio: StdioOptions,
  opts?: RunCommandOptions,
): Promise<string> {
  const { timeout, ...spawnOpts } = opts ?? {};
  return new Promise((resolve, reject) => {
    const proc = spawn(cmd, args, { stdio, ...spawnOpts });
    let stdout = "";
    proc.stdout?.on("data", (chunk: Buffer) => {
      stdout += chunk.toString();
    });
    let timedOut = false;
    const timer = timeout
      ? setTimeout(() => {
          timedOut = true;
          proc.kill("SIGKILL");
        }, timeout)
      : undefined;
    proc.on("close", (code) => {
      if (timer !== undefined) clearTimeout(timer);
      if (timedOut) {
        reject(new Error(`"${cmd}" timed out after ${timeout} ms`));
      } else if (code === 0) {
        resolve(stdout);
      } else {
        reject(new Error(`"${cmd}" exited with code ${code}`));
      }
    });
    proc.on("error", () => {
      Message.error(`  ${cmd}: command not found`);
      process.exit(1);
    });
  });
}

/** Run a command, letting it write straight to this process's stdout and stderr. */
export function runCommand(cmd: string, args: string[], opts?: RunCommandOptions): Promise<void> {
  return spawnAndWait(cmd, args, "inherit", opts).then(() => undefined);
}

/**
 * Run a command and resolve with its stdout, leaving stderr inherited.
 *
 * The two streams carry different audiences: a caller that speaks a machine-parseable
 * protocol on stdout (`arkts tool hooks` prints one output.json path per line) puts its
 * human-facing logs on stderr. Piping stdout keeps those protocol lines out of the
 * terminal while warnings and errors stay visible.
 */
export function runCommandCapture(cmd: string, args: string[], opts?: RunCommandOptions): Promise<string> {
  return spawnAndWait(cmd, args, ["inherit", "pipe", "inherit"], opts);
}
