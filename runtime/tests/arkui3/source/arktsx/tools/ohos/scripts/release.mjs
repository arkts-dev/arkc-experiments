#!/usr/bin/env node

import { Command } from "commander"
import { execSync } from "child_process"
import path from "path"
import fs from "fs"
import url from "url"
import { execCmdSync } from "../../utils/system.mjs"
import { Message } from "../../utils/log/message.mjs"

const __dirname = path.dirname(url.fileURLToPath(import.meta.url))
const pkgRoot = path.resolve(__dirname, "..")

function readPkg() {
  return JSON.parse(fs.readFileSync(path.join(pkgRoot, "package.json"), "utf8"))
}

function nextVersion() {
  const [major, minor, patch] = readPkg().version.split(".").map(Number)
  return `${major}.${minor}.${patch + 1}`
}

function bumpVersionInPlace() {
  const pkgPath = path.join(pkgRoot, "package.json")
  let raw = fs.readFileSync(pkgPath, "utf8")
  const match = raw.match(/^(\s*)"version"\s*:\s*"([^"]+)"/m)
  if (!match) throw new Error("Version field not found in package.json")
  const [full, indent] = match
  const next = nextVersion()
  raw = raw.replace(full, `${indent}"version": "${next}"`)
  fs.writeFileSync(pkgPath, raw)
}

function doBump(dryRun) {
  const from = readPkg().version
  const to = nextVersion()
  if (dryRun) {
    console.log(`Would bump version: ${from} → ${to}`)
    return
  }
  let lastVer
  try {
    const repoRoot = execSync("git rev-parse --show-toplevel", { cwd: pkgRoot, encoding: "utf8" }).trim()
    const relPath = path.relative(repoRoot, path.join(pkgRoot, "package.json"))
    const raw = execSync(`git show HEAD:${relPath}`, { cwd: pkgRoot, encoding: "utf8" })
    lastVer = JSON.parse(raw).version
  } catch {
    lastVer = from
  }
  if (from !== lastVer) {
    console.log(`Version already bumped: ${lastVer} → ${from}`)
    return
  }
  bumpVersionInPlace()
  console.log(`Version bumped: ${from} → ${to}`)
}

const PACK_CONTENT = {
  dirs: ["dist", "cacert"],
  files: ["package.json", ".ohconf.json"],
  globs: ["*.md"],
}

function doPack(dryRun) {
  const pkg = readPkg()
  const archive = `oh-tool-${pkg.version}.tgz`
  if (dryRun) {
    console.log(`Would pack: ${archive}`)
    console.log("Contents:")
    for (const d of PACK_CONTENT.dirs) {
      const entries = fs.readdirSync(path.join(pkgRoot, d), { recursive: true })
      for (const f of entries) console.log(`  ${d}/${f}`)
    }
    for (const f of PACK_CONTENT.files) console.log(`  ${f}`)
    for (const g of PACK_CONTENT.globs) {
      const matches = fs.readdirSync(pkgRoot).filter(f => {
        const re = new RegExp("^" + g.replace(/\./g, "\\.").replace(/\*/g, ".*") + "$")
        return re.test(f)
      })
      for (const m of matches) console.log(`  ${m}`)
    }
    return
  }
  execSync("npm run compile", { cwd: pkgRoot, stdio: "inherit" })
  const dir = `oh-tool-${pkg.version}`
  execSync(`mkdir -p "${dir}/dist" && cp -r ${[...PACK_CONTENT.dirs, ...PACK_CONTENT.globs, ...PACK_CONTENT.files].join(" ")} "${dir}/"`, {
    cwd: pkgRoot, stdio: "inherit", shell: true,
  })
  // Rewrite .ohconf.json with version keys only
  const ohconf = JSON.parse(fs.readFileSync(path.join(pkgRoot, ".ohconf.json"), "utf8"))
  fs.writeFileSync(path.join(pkgRoot, dir, ".ohconf.json"), JSON.stringify({
    sdk_version: ohconf.sdk_version,
    tools_version: ohconf.tools_version,
  }, null, 4) + "\n")
  execSync(`tar -czf "${archive}" "${dir}" && rm -rf "${dir}"`, {
    cwd: pkgRoot, stdio: "inherit", shell: true,
  })
  console.log(`Packed: ${archive}`)
}

function nexusAuthHeader() {
  if (!process.env.OPENLAB_USERNAME || !process.env.OPENLAB_PASSWORD) {
    console.error("Error: OPENLAB_USERNAME and OPENLAB_PASSWORD must be set in the environment")
    process.exit(1)
  }
  const enc = Buffer.from(`${process.env.OPENLAB_USERNAME}:${process.env.OPENLAB_PASSWORD}`).toString("base64")
  return `Basic ${enc}`
}

async function doUpload(dryRun) {
  const pkg = readPkg()
  const archive = `oh-tool-${pkg.version}.tgz`
  const archivePath = path.join(pkgRoot, archive)
  if (!dryRun && !fs.existsSync(archivePath)) {
    console.error(`Error: ${archive} not found. Run 'npm run pack' first.`)
    process.exit(1)
  }
  const latestUrl = "https://nexus.cn.bz-openlab.ru:10443/repository/koala-raw/oh-tool/latest.version"

  if (dryRun) {
    console.log(`Would run:`)
    console.log(`  node cli.mjs upload -p oh-tool -a ${archive} -v ${pkg.version}`)
    console.log(`  echo "${pkg.version}" > latest.version`)
    console.log(`  curl -sS --upload-file latest.version "${latestUrl}"`)
    return
  }

  // Upload archive
  const cli = path.resolve(pkgRoot, "../storage/openlab/cli.mjs")
  execCmdSync("node", [cli, "upload", "-p", "oh-tool", "-a", archive, "-v", pkg.version], {
    workdir: pkgRoot,
    stdio: "inherit",
  })

  // Upload latest.version via curl
  const filePath = path.join(pkgRoot, "latest.version")
  fs.writeFileSync(filePath, pkg.version + "\n")
  Message.info(`Uploading ${latestUrl} <- latest.version`)
  const auth = nexusAuthHeader()
  execCmdSync("curl", [
    "-f", "-sS", "--max-time", "10",
    "-H", `Authorization: ${auth}`,
    "--upload-file", "latest.version",
    latestUrl
  ], { workdir: pkgRoot, shell: false, stdio: "inherit" })
  Message.success("latest.version uploaded")
  fs.unlinkSync(filePath)
}

const app = new Command("release")

app
  .description("Bump version, pack, and upload the oh-tool distribution. Default: all.")
  .option("-b, --bump-version", "bump patch version only")
  .option("-p, --pack", "pack only (compile and create .tgz)")
  .option("-u, --upload", "upload only")
  .option("-n, --dry-run", "show what would be done without executing")
  .action(async (options) => {
    const dry = options.dryRun
    const all = !options.bumpVersion && !options.pack && !options.upload
    if (options.bumpVersion || all) doBump(dry)
    if (options.pack || all) doPack(dry)
    if (options.upload || all) await doUpload(dry)
  })

app.parse()
