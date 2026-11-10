# oh-tool

CLI for building, signing, running, and debugging ArkUI projects on OpenHarmony devices.

## Usage

### Inside the arkui3 repo

```bash
npx oh-tool <command> -p `pwd`
```

`npx` may change the working directory, so always pass `pwd` to pin the project root.

### Standalone (via published tarball)

```bash
./oh-tool <command>
```

The `oh-tool` shell wrapper runs `dist/oh-tool.mjs` when available, falling back to `cli/cli.mjs` for development.

## Building the tool

The tool source lives in `cli/`. Rollup bundles `cli/cli.mjs` → `dist/oh-tool.mjs` and copies `oh-tool` → `dist/oh-tool` (see `rollup.config.mjs`).

```bash
# From the root — one command that installs everything:
npm run setup          # installs workspace deps, compiles all packages including oh-tool
# Or, from arktsx/tools/ohos
npm install            # installs only oh-tool dependencies

npm run compile        # Rollup: cli/cli.mjs → dist/oh-tool.mjs, oh-tool → dist/oh-tool
```

After `npm run compile`, the tool is ready: `npx oh-tool <command>` or `./oh-tool <command>`.

### Packaging and uploading

Set OpenLab credentials in your environment:

```bash
export OPENLAB_USERNAME=<username>
export OPENLAB_PASSWORD=<password>
```

Bump version, pack, and upload the oh-tool distribution to OpenLab:

```bash
npm run bump-version   # bump patch version
npm run pack           # compile and create .tgz
npm run upload         # upload archive + latest.version
npm run release        # bump + pack + upload

# Or combine:
node scripts/release.mjs        # bump + pack + upload (default)
node scripts/release.mjs -b     # bump only
node scripts/release.mjs -p     # pack only
node scripts/release.mjs -u     # upload only
node scripts/release.mjs -n     # dry-run to preview
```

`release.mjs` manages `package.json` versioning and produces `oh-tool-<version>.tgz`. The versioned archive is uploaded to OpenLab via the `openlab` CLI, and a `latest.version` file at `oh-tool/latest.version` via curl.

### Downloading a published version

```bash
# Specific version:
AUTH="Basic $(echo -n "${OPENLAB_USERNAME}:${OPENLAB_PASSWORD}" | base64)" && curl -H "Authorization: $AUTH" -O "https://nexus.cn.bz-openlab.ru:10443/repository/koala-raw/oh-tool/<version>/oh-tool-<version>.tgz"

# Latest version:
AUTH="Basic $(echo -n "${OPENLAB_USERNAME}:${OPENLAB_PASSWORD}" | base64)" && V=$(curl -s -H "Authorization: $AUTH" "https://nexus.cn.bz-openlab.ru:10443/repository/koala-raw/oh-tool/latest.version") && curl -H "Authorization: $AUTH" -O "https://nexus.cn.bz-openlab.ru:10443/repository/koala-raw/oh-tool/$V/oh-tool-$V.tgz"
```

# Extract and use:
tar -xzf oh-tool-<version>.tgz
export PATH=$PATH:`pwd`/oh-tool-<version>/dist
oh-tool -h
```

## Prerequisites

An OpenHarmony SDK and command-line tools must be available. The tool discovers them in this order:

1. `.ohconf.json` in the project (or ancestor directory)
2. Environment variables: `DEVECO_SDK_HOME` / `HOS_SDK_HOME` / `OHOS_SDK_HOME` (SDK), `DEVECO_TOOLS_HOME` / `OHOS_TOOLS_HOME` (tools)
3. `OHCONF_<key>` env vars — override any `.ohconf.json` key (see below)

Use `download` to fetch them if needed.

## .ohconf.json

Configures SDK/tools versions and destinations. All keys are optional — CLI defaults are used when absent.

The file is searched in this order:

1. `-c` / `--conf` flag passed to any command
2. `.ohconf.json` in the current working directory
3. Default: `.ohconf.json` shipped with the package

```jsonc
{
  "sdk_version": "26.0.0.25",       # desired SDK version
  "sdk_path": "./sdk",              # where to download/expect the SDK
  "tools_version": "6.1.1.816",     # desired command-line tools version
  "tools_path": "./tools"           # where to download/expect the tools
}
```

| Key | Default |
|-----|---------|
| `sdk_version` | — (4-part, e.g. `6.0.0.49` or `26.0.0.24`; `create` derives the API version from it) |
| `sdk_path` | `~/OpenHarmony/sdk` |
| `sdk_branch_name` | `master` |
| `tools_version` | — (required for download) |
| `tools_path` | `~/OpenHarmony/tools` |

Paths are relative to the `.ohconf.json` file. `~/` is expanded to the user home directory.

### `name` and `path` groups

Nested keys under `name` and `path` groups are accessed via `info --name <key>` and `ohConf.path(key)` / `ohConf.name(key)`:

```jsonc
{
  "name": {
    "module": "entry",        // oh-tool info --name module
    "ability": "MainAbility"  // oh-tool info --name ability
  },
  "path": {
    "toolchains": "./custom"  // oh-tool info -n toolchains
  }
}
```

### Env var overrides

Any `.ohconf.json` key can be overridden with an `OHCONF_<key>` environment variable. The env var takes precedence over all other sources (config file, hardcoded env vars, `-c` flag).

Nested keys use underscore-joined names:

| Env var | Overrides |
|---------|-----------|
| `OHCONF_sdk_path` | `sdk_path` |
| `OHCONF_sdk_version` | `sdk_version` |
| `OHCONF_tools_path` | `tools_path` |
| `OHCONF_tools_version` | `tools_version` |
| `OHCONF_name_module` | `name.module` |
| `OHCONF_path_toolchains` | `path.toolchains` |

**Example:**

```bash
# Override SDK path without touching .ohconf.json
OHCONF_sdk_path=/opt/sdk oh-tool info -p native

# Override name module
OHCONF_name_module=CustomModule oh-tool info --name module
```

## Commands

### download

Download the OpenHarmony SDK, command-line tools, or both.

```
oh-tool download [options]
```

| Option | Description |
|--------|-------------|
| `-a, --artifact <name>` | `sdk` or `tools` (default: both) |
| `-d, --destination <path>` | Destination path (default: `~/OpenHarmony/<artifact>`) |
| `-v, --version <version>` | SDK or tools version (default: from `.ohconf.json`) |
| `-b, --branch-name <name>` | SDK branch name (default: `master`, ignored for tools) |
| `-l, --list` | List artifact versions available for download and installed locally |
| `-c, --conf <path>` | Path to `.ohconf.json` |
| `--insecure` | Skip TLS certificate verification (preferred: fix the trust store or use `--cacert`) |
| `--cacert <path>` | Verify TLS against a specific CA bundle instead of the system store |

Downloads honor `http(s)_proxy`/`all_proxy` env vars (via proxy agents — Node.js's built-in `https` module ignores them), so they work behind a local proxy such as cntlm; `no_proxy`/`NO_PROXY` excludes hosts, curl-style. The proxy and TLS options apply to every network request of the shared `Http` helper (downloads, API queries, uploads). `OH_TOOL_INSECURE=1` and `OH_TOOL_CACERT=<path>` enable the same TLS options globally; a warning is printed while certificate verification is disabled.

Large downloads from range-capable servers are fetched in 4 parallel byte-range segments (like browsers do), which multiplies throughput when a single connection is capped — by the proxy or per-stream flow control. `OH_TOOL_DOWNLOAD_SEGMENTS=<n>` tunes the segment count; `0` or `1` forces a single stream. Interrupted downloads resume single-stream from the partial `.download` file.

**Examples:**

```bash
# Download both SDK and tools using .ohconf.json settings
oh-tool download

# Download only the SDK
oh-tool download -a sdk

# List available SDK versions
oh-tool download -a sdk -l

# Download a specific SDK version
oh-tool download -a sdk -v 5.0.0.125 -b release

# Behind a local proxy on a host without a trusted certificate
oh-tool download --cacert /path/to/root-ca.pem
```

### create

Scaffold a new ArkUI "Hello World" project from the bundled template.

```
oh-tool create [options]
```

| Option | Description |
|--------|-------------|
| `-p, --path <path>` | Output directory (default: `./helloworld`) |
| `-a, --app-name <name>` | Application display name (default: basename of output directory) |
| `-v, --api-version <version>` | API version e.g. `20` or `26.0.0` (default: derived from `.ohconf.json`) |
| `-c, --conf <path>` | Path to `.ohconf.json` |

The template generates a white-background app with centered "Hello World!" text and a "say hello" button that randomizes the text color on click.

The `api-version` format depends on the API level: numeric for API < 24 (e.g. `20`), 3-part string for API >= 24 (e.g. `26.0.0`). When omitted, it is derived automatically from the SDK's `ets/oh-uni-package.json` combined with the `sdk_version` in `.ohconf.json`.

**Examples:**

```bash
# Create a project (defaults to ./helloworld)
oh-tool create

# Create with a custom path, app name, and API version
oh-tool create -p ./my-app -a "My App" -v 20
```

### build

Build the OpenHarmony project. Ohpm dependencies are installed by default.

```
oh-tool build [options]
```

| Option | Description |
|--------|-------------|
| `-p, --project-root <path>` | Project root directory |
| `-t, --target <target>` | Build target: `hap`, `har`, `app` (default: `hap`) |
| `-m, --mod <mod>` | Project mode: `app`, `test` (default: `app`) |
| `-S, --no-sign` | Skip signing after build (sign is default) |
| `-O, --no-ohpm-install` | Skip ohpm dependencies install |
| `-y, --sync` | Sync project config before build |
| `-e, --extra-options <opts>` | Extra options to hvigor (comma-separated) |
| `-V, --verbose` | Log commands |
| `-c, --conf <path>` | Path to `.ohconf.json` |

**Examples:**

```bash
# Build HAP (signs by default)
oh-tool build

# Build HAP without signing
oh-tool build -S

# Build HAR library
oh-tool build -t har

# Build without ohpm install
oh-tool build -O

# Build test module
oh-tool build -m test
```

### sign

Sign a previously built artifact.

```
oh-tool sign [options]
```

| Option | Description |
|--------|-------------|
| `-c, --conf <path>` | Path to `.ohconf.json` |
| `-p, --project-root <path>` | Project root directory |
| `-t, --target <target>` | Build target: `hap`, `app` (default: `hap`) |
| `-m, --mod <mod>` | Project mode: `app`, `test` (default: `app`) |
| `-s, --system-core` | Sign as system-core application |
| `-V, --verbose` | Log commands |

#### Stock certificate (local development)

The bundled OpenHarmony test cert/keystore/profile is sufficient for
`hdc install` and local testing.

```bash
npx oh-tool sign -t hap -p <project>
```

#### AGC release certificate (AppGallery submission)

Sign HAPs and App Packs for AppGallery using developer-specific materials:

Developer-specific AGC release cert is required for AppGallery.
Set environment variables pointing to AGC materials:

```bash
export OH_SIGN_APP_CERT="/path/to/release.cer"
export OH_SIGN_KEYSTORE="/path/to/keystore.p12"
export OH_SIGN_KEY_ALIAS="release-key-alias"
export OH_SIGN_KEY_PWD="key-password"
export OH_SIGN_KEYSTORE_PWD="keystore-password"
export OH_SIGN_PROFILE="/path/to/release.p7b"
```

If `OH_SIGN_PROFILE` is not set, `sign` falls back to
`generated/signature/<bundle>.p7b`.

```bash
npx oh-tool sign -t hap -p <project>
npx oh-tool sign -t app -p <project>
```

Obtaining the release certificate:

1. Generate a keypair and CSR:
   ```bash
   java -jar hap-sign-tool.jar generate-keypair -keyAlias <alias> \
     -keyAlg ECC -keySize NIST-P-256 -keystoreFile <keystore.p12> ...
   java -jar hap-sign-tool.jar generate-csr -keyAlias <alias> \
     -subject "C=CN,O=<org>,OU=<unit>,CN=<name>" -signAlg SHA256withECDSA \
     -keystoreFile <keystore.p12> -outFile <output.csr>
   ```
2. Submit the CSR on AppGallery Connect → Certificate management → download `.cer`.
3. Create a release profile on AGC tied to that cert → download `.p7b`.

Full walkthrough:
https://medium.com/@zhuananmy01/how-to-generate-signing-files-before-release-your-harmonyos-app-666a17396a62

#### App Pack: two signature layers

An OpenHarmony App Pack (`.app`) is a zip containing signed module HAPs and
`pack.info`. It has two independent signature layers. Both are verified by
`hap-sign-tool.jar verify-app` — the signing block validation tool bundled
with the OHOS SDK:

| Layer | Signed by | Verify command |
|---|---|---|
| Inner HAP (`entry-default.hap`) | `sign-app` (default `.hap` form) | `verify-app -inFile <hap>` |
| `.app` container (outer zip) | `sign-app -inForm zip` | `verify-app -inForm zip -inFile <app>` |

`signAppPack` performs both signatures: signs the inner HAP, repacks, then
signs the `.app` container. A pack signed with only one layer will fail
the corresponding `verify-app` check.

`signAppPack` also patches `pack.info` on the fly: `releaseType: Beta1`
(produced by `assembleApp`) is automatically changed to `Release`.

### run

Manage the application lifecycle on a connected device.

```
oh-tool run [options]
```

| Option | Description |
|--------|-------------|
| `-c, --conf <path>` | Path to `.ohconf.json` |
| `-p, --project-root <path>` | Project root directory |
| `-b, --build` | Build before running |
| `-i, --install` | Install the HAP on device (default when no lifecycle flags are passed) |
| `-u, --uninstall` | Uninstall the HAP from device |
| `-r, --run` | Run the app on device (default when no lifecycle flags are passed) |
| `-s, --stop` | Stop the app on device |
| `-t, --run-timeout <timeout>` | Run timeout in ms |
| `-m, --mod <mod>` | Project mode: `app`, `test` (default: `app`) |
| `-l, --list-devices` | List connected devices |
| `-o, --hdc-extra-opts <opts>` | Extra options passed to HDC |
| `-V, --verbose` | Log commands |

**Examples:**

```bash
# Install and run (default)
oh-tool run

# Build, then install and run
oh-tool run -b

# Uninstall only
oh-tool run -u

# List connected devices
oh-tool run -l
```

### log

Stream or clear hilog output from the device.

```
oh-tool log [options]
```

| Option | Description |
|--------|-------------|
| `-c, --conf <path>` | Path to `.ohconf.json` |
| `-p, --project-root <path>` | Project root directory |
| `-a, --all` | Show all log |
| `-b, --bundle-name <name>` | Filter by bundle name |
| `-t, --tag <tag>` | Filter by hilog tag (comma-separated for multiple) |
| `-r, --clear` | Clear hilog buffer and exit |
| `-V, --verbose` | Log commands |

**Examples:**

```bash
# Stream logs for the current project
oh-tool log

# Clear hilog buffer
oh-tool log -r
```

### version

Print the oh-tool version with the global option:

```
oh-tool --version
```

### info

Query SDK/tools paths, versions, and config values.

```
oh-tool info [options]
```

| Option | Description |
|--------|-------------|
| `-p, --sdk-component-path <component>` | Print path to SDK component: `hdc`, `sdk`, `native`, `toolchains`, `ets` |
| `-v, --version <artifact>` | Print version: `sdk` or `tools` |
| `-n, --name <key>` | Print any `.ohconf.json` value |
| `-c, --conf <path>` | Path to `.ohconf.json` |

**Examples:**

```bash
# Print SDK version
oh-tool info --version sdk

# Print HDC path
oh-tool info -p hdc

# Print any config value
oh-tool info -n sdk_path
```

## Typical Workflow

### First-time setup

```bash
# 1. Download SDK and tools
oh-tool download

# 2. Verify
oh-tool info --version sdk
oh-tool info --version tools
```

### Create a new project

```bash
# Scaffold from template into ./helloworld (default)
oh-tool create

# Custom path and name (API version derived from sdk_version in .ohconf.json)
oh-tool create -p ./my-app -a "My App"

# Or specify the API version explicitly
oh-tool create -p ./my-app -a "My App" -v 20
```

### Build and run

```bash
# Build, sign, install, and run in one command
oh-tool run -b

# Or step by step:
oh-tool build             # build + sign (default)
oh-tool run               # install + run (default)
```

### Debug

```bash
# Stream logs with a tag filter
oh-tool log -t MyApp

# Clear logs first
oh-tool log -r && oh-tool log -t MyApp
```

