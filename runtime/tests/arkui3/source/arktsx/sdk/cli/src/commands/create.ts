import { Command } from "commander";
import * as fs from "fs";
import * as path from "path";
import { Message } from "../utils/message";

const TEXT_EXTENSIONS = new Set([
  ".ets", ".mjs", ".js", ".ts", ".json", ".json5", ".yaml", ".yml",
  ".kt", ".kts", ".xml", ".properties", ".pro", ".bat",
  ".md", ".css", ".html", ".txt", ".gitignore",
  ".plist", ".sh", ".mm", ".h", ".cc", ".cpp", ".cmake",
  ".pbxproj", ".xcscheme", ".xcworkspacedata", ".xcconfig",
]);

function isTextFile(filePath: string): boolean {
  const ext = path.extname(filePath).toLowerCase();
  return TEXT_EXTENSIONS.has(ext);
}

/**
 * Applies placeholder substitutions to template content or filenames.
 *
 *   {{key}}           - direct value substitution
 *   {{$relpath(key)}} - value as a path relative to the output file's directory
 *
 * The replacements map is keyed by the full placeholder (e.g. `{{bundleName}}`).
 * Unknown placeholders are left intact so future templates can introduce
 * new keys without breaking existing renders.
 *
 * `outFile` doubles as the mode switch:
 *   - omitted  → filename mode: only direct {{key}} substitution applies
 *   - provided → content mode: regex handles both {{key}} and {{$relpath(key)}},
 *                anchored to path.dirname(outFile)
 */
function applyReplacements(
  input: string,
  replacements: Map<string, string>,
  outFile?: string,
): string {
  if (outFile === undefined) {
    let result = input;
    for (const [placeholder, value] of replacements) {
      result = result.replaceAll(placeholder, value);
    }
    return result;
  }
  // Content: regex matches both {{$relpath(key)}} and {{key}}.
  // Alternation tries the $relpath branch first.
  const outDir = path.dirname(outFile);
  const pattern = /\{\{(?:\$relpath\(([^)]+)\)|([^}]+))\}\}/g;
  return input.replace(pattern, (match, relpathKey: string | undefined, key: string | undefined) => {
    const actualKey = relpathKey ?? key;
    if (actualKey === undefined) return match;
    const placeholder = `{{${actualKey}}}`;
    if (!replacements.has(placeholder)) return match;
    const value = replacements.get(placeholder)!;
    if (relpathKey !== undefined) {
      return path.relative(outDir, value);
    }
    return value;
  });
}

function copyTemplate(
  srcDir: string,
  destDir: string,
  replacements: Map<string, string>,
): void {
  const entries = fs.readdirSync(srcDir, { withFileTypes: true });
  for (const entry of entries) {
    if (entry.name === "." || entry.name === "..") continue;

    const entryName = applyReplacements(entry.name, replacements);

    const srcPath = path.join(srcDir, entry.name);
    const destPath = path.join(destDir, entryName);

    if (entry.isDirectory()) {
      fs.mkdirSync(destPath, { recursive: true });
      copyTemplate(srcPath, destPath, replacements);
    } else if (entry.isFile()) {
      if (isTextFile(srcPath)) {
        const content = fs.readFileSync(srcPath, "utf-8");
        const applied = applyReplacements(content, replacements, destPath);
        fs.writeFileSync(destPath, applied, "utf-8");
      } else {
        // Binary file — copy without replacement
        fs.copyFileSync(srcPath, destPath);
      }
    }
  }
}

export function registerCreate(program: Command): void {
  program
    .command("create")
    .description("Create a new ArkUI3 project from a template")
    .argument("<name>", "Project name or path")
    .option("-p, --path <dir>", "Target directory (defaults to project name)")
    .option("-t, --template <name>", "Template name", "default")
    .option("-d, --description <text>", "Project description", "")
    .option(
      "--bundle-name <package>",
      "Bundle/package name (default: com.example.<name>)",
    )
    .action(
      (
        name: string,
        options: {
          path?: string;
          template?: string;
          description?: string;
          bundleName?: string;
        },
      ) => {
        const targetDir = path.resolve(options.path ?? name);
        const template = options.template ?? "default";
        const description = options.description ?? "";
        const appName = path.basename(targetDir);

        // Check target directory
        if (fs.existsSync(targetDir)) {
          const entries = fs.readdirSync(targetDir);
          if (entries.length > 0) {
            Message.error(`Directory ${targetDir} already exists and is not empty`);
            process.exit(1);
          }
        }

        // Compute package names
        const sanitized = appName.replace(/[^a-zA-Z0-9]/g, "").toLowerCase();
        const packageName = `arktsx.${sanitized}`;
        const bundleName =
          options.bundleName ?? `com.arkui3.${sanitized}`;

        // Find template directory:
        //   compiled: dist/arkui3.js -> dist/templates/<template>/
        //   source:   src/commands/create.ts -> src/templates/<template>/
        const templateDir = path.join(
          __dirname,
          "templates",
          template,
        );
        if (!fs.existsSync(templateDir)) {
          Message.error(`Template "${template}" not found at ${templateDir}`);
          process.exit(1);
        }

        // Compute SDK paths relative to this CLI tool (arkui3.js)
        const sdkRoot = path.resolve(__dirname, "../../../..");
        const sdkNodeModulesDir = path.join(sdkRoot, "node_modules");
        const sdkArktsxDir = path.join(sdkRoot, "arktsx");
        const androidCoreDir = path.join(sdkRoot, "packages", "arktsx.ui", "platforms", "android");
        const appEntryClass = `${packageName}.main.MainLauncher`;
        // OHOS module names must be dot-free (arktsx.audio -> arktsxaudio)
        const libraryName = packageName.replaceAll(".", "");

        // Build replacements
        const replacements = new Map<string, string>([
          ["{{appName}}", appName],
          ["{{packageName}}", packageName],
          ["{{libraryName}}", libraryName],
          ["{{description}}", description],
          ["{{bundleName}}", bundleName],
          ["{{appEntryClass}}", appEntryClass],
          ["{{sdkRoot}}", sdkRoot],
          ["{{sdkNodeModulesDir}}", sdkNodeModulesDir],
          ["{{sdkArktsxDir}}", sdkArktsxDir],
          ["{{androidCoreDir}}", androidCoreDir],
          ["{{arktsSdkPath}}", sdkRoot],
        ]);

        // Ensure target dir exists
        fs.mkdirSync(targetDir, { recursive: true });

        // Copy template
        copyTemplate(templateDir, targetDir, replacements);

        // Restore execute permissions (lost during text file copy)
        const gradlewPath = path.join(targetDir, "platforms/android/gradlew");
        if (fs.existsSync(gradlewPath)) {
            fs.chmodSync(gradlewPath, 0o755);
        }

        console.log("");
        Message.success(`Created ${appName} in ${targetDir}`);
        console.log("");
        console.log("  Next steps:");
        console.log("");
        console.log(`    cd ${name}`);
        console.log(`    arkui3 run -p linux`);
        console.log(`    arkui3 run -p macos`);
        console.log(`    arkui3 run -p ios`);
        console.log(`    arkui3 run -p ohos`);
        console.log(`    arkui3 run -p android`);
        console.log("");
      },
    );
}
