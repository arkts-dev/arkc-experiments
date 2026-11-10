import { existsSync } from "fs";
import { join } from "path";
import overviewText from "../docs/overview.md";
import bugsText from "../docs/BUGS.md";

/**
 * Resolve the absolute path to the framework docs directory that ships
 * alongside the bundled CLI (dist/docs/framework). After bundling,
 * `__dirname` is dist/, so the docs live directly under it.
 */
function resolveDocsDir(): string {
  return join(__dirname, "docs", "framework");
}

/**
 * Resolve the absolute path to the Coding Standards guide that ships
 * alongside the bundled CLI (dist/docs/Coding_Standards.md).
 */
function resolveCodingStandardsPath(): string {
  return join(__dirname, "docs", "Coding_Standards.md");
}

/**
 * Resolve the absolute path to the Incremental Engine guide that ships
 * alongside the bundled CLI (dist/docs/framework/Incremental_Engine.md —
 * it lives with the other framework topic docs).
 */
function resolveIncrementalEnginePath(): string {
  return join(__dirname, "docs", "framework", "Incremental_Engine.md");
}

/**
 * Return the inlined BUGS.md content as a formatted block.
 * BUGS.md is bundled into the CLI at build time by rollup (just like
 * overview.md), so it requires no runtime file read.
 */
function getBugsContent(): string {
  return bugsText
    .trim()
    .split("\n")
    .map((line) => "  " + line)
    .join("\n");
}

/**
 * Return the bundled overview with the {{DOCS_DIR}}, {{CODING_STANDARDS_PATH}},
 * {{INCREMENTAL_ENGINE_PATH}} and {{BUGS_CONTENT}} sentinels replaced by their
 * resolved absolute paths or runtime file content. If the docs directory or
 * any of the top-level guides are missing (e.g. a published package that
 * skipped the copy:docs build step), a short warning is appended so the user
 * knows where to look.
 *
 * Intended to be prepended to Commander's default help output (via
 * `addHelpText("before", ...)`), so the CLI reference — usage, options and
 * subcommands — is printed at the very end, right above the prompt.
 */
export function getOverviewText(): string {
  const docsDir = resolveDocsDir();
  const docsExist = existsSync(docsDir);
  const codingStandardsPath = resolveCodingStandardsPath();
  const codingStandardsExist = existsSync(codingStandardsPath);
  const incrementalEnginePath = resolveIncrementalEnginePath();
  const incrementalEngineExist = existsSync(incrementalEnginePath);
  const bugsContent = getBugsContent();
  let text = overviewText
    .replace("{{BUGS_CONTENT}}", bugsContent)
    .replace("{{DOCS_DIR}}", docsDir)
    .replace("{{CODING_STANDARDS_PATH}}", codingStandardsPath)
    .replace("{{INCREMENTAL_ENGINE_PATH}}", incrementalEnginePath);
  const notes: string[] = [];
  if (!docsExist) {
    notes.push(
      "  NOTE: the framework docs directory above was not found at this install.\n" +
      "  Reinstall or rebuild @arktsx/sdk to restore the topic docs."
    );
  }
  if (!codingStandardsExist) {
    notes.push(
      "  NOTE: the Coding Standards guide above was not found at this install.\n" +
      "  Reinstall or rebuild @arktsx/sdk to restore it."
    );
  }
  if (!incrementalEngineExist) {
    notes.push(
      "  NOTE: the Incremental Engine guide above was not found at this install.\n" +
      "  Reinstall or rebuild @arktsx/sdk to restore it."
    );
  }
  if (notes.length > 0) {
    text += "\n\n" + notes.join("\n\n") + "\n";
  }
  return text;
}
