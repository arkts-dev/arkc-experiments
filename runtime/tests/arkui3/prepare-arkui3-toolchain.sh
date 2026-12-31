#!/usr/bin/env bash
# Expose the coverage build in Panda SDK layout; install nothing.
set -euo pipefail
ARKC_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
python3 - "$ARKC_ROOT" "${ARKC_BUILD:-$ARKC_ROOT/build/default}" <<'PY'
import json, pathlib, shlex, subprocess, sys
root, build = (pathlib.Path(p).resolve() for p in sys.argv[1:])
view = root / "build/arkui3-toolchain"
for artifact in ["bin/es2panda", "bin/ark", "bin/ark_link", "lib/libes2panda-public.so", "lib/libes2panda-lib.so",
                 "plugins/ets/etsstdlib.abc", "plugins/ets/etsstdlib.abc.etsd"]:
    if not (build / artifact).is_file():
        raise SystemExit(f"Missing build artifact: {build / artifact}")
links = {"linux_host_tools/bin": build / "bin", "linux_host_tools/lib": build / "lib",
         "ets/stdlib": root / "runtime/plugins/ets/stdlib",
         "ets/etsstdlib.abc": build / "plugins/ets/etsstdlib.abc",
         "ets/etsstdlib.abc.etsd": build / "plugins/ets/etsstdlib.abc.etsd"}
for rel, target in links.items():
    destination = view / rel
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.is_symlink():
        if destination.resolve() == target.resolve():
            continue
        destination.unlink()
    elif destination.exists():
        raise SystemExit(f"Refusing to replace non-symlink: {destination}")
    destination.symlink_to(target)
revisions = json.loads((root / "SOURCE.json").read_text())
(view / "package.json").write_text(json.dumps({"name": "@panda/sdk", "version": "0.0.0-local-coverage", "private": True}, indent=2) + "\n")
(view / "provenance.json").write_text(json.dumps({"build": str(build), "revisions": revisions}, indent=2) + "\n")
profiles = root / "build/default/profiles/arkui3-workload"
profiles.mkdir(parents=True, exist_ok=True)
env = {"PANDA_SDK_PATH": str(view), "ARK_PATH": str(build / "bin/ark"),
       "ARKLINK_PATH": str(build / "bin/ark_link"),
       "LLVM_PROFILE_FILE": str(profiles / "%m-%p.profraw"), "CMAKE_BUILD_PARALLEL_LEVEL": "24"}
(view / "env.sh").write_text("".join(f"export {key}={shlex.quote(value)}\n" for key, value in env.items()))
print(f"Prepared local toolchain view. Source: {view}/env.sh")
PY
