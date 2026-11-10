Tests oh-tool CLI commands using the real `../.ohconf.json` (resolved automatically after the stub was removed).

The test must be run from this directory:

```bash
cd test && bash test-oh-tool.sh          # quiet
cd test && bash test-oh-tool.sh -v       # verbose (stream subcommand output)
```

## Test coverage

- **version** — prints the tool version
- **download** — discovers SDK and tools (both, sdk-only, tools-only)
- **download --list** — lists artifact versions available for download
  (requires OPENLAB credentials; sdk list includes the configured
  `sdk_version`, tools list the configured `tools_version`) and versions
  installed at the default locations (`~/OpenHarmony/sdk`, `~/OpenHarmony/tools`;
  installed lists include the configured versions)
- **info -v** — prints sdk/tools version from config
- **info -p** — prints component paths (sdk, hdc, native, toolchains, ets)
- **env var overrides** — `OHCONF_<key>` env vars override config values
- **create** — scaffolds a project into `$TMPDIR/oh-tool-test-app`, verifies the
  app name, SDK version format (numeric for API < 24, string for >= 24)
- **build** — builds the scaffolded project and checks the HAP was produced

The test app is created in `${TMPDIR:-/tmp}/oh-tool-test-app` (outside the
monorepo workspace so hvigor's npm calls don't hit workspace errors).
