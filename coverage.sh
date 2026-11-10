#!/usr/bin/env bash
set -euo pipefail
ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
python3 - "$ROOT" <<'PY'
import json, os, pathlib, re, subprocess, sys
root = pathlib.Path(sys.argv[1])
build = pathlib.Path(os.environ.get("ARKC_BUILD", root / "build/cov"))
profiles = list((build / "profiles/tests").rglob("*.profraw"))
for directory in ["arkui3-apps", "arkui3-ci"]:
    profiles += list((root / "build" / directory / "profiles").glob("*.profraw"))
if not profiles:
    raise SystemExit("No test profiles; run ./test.sh or ./apps.sh first")
out = build / "coverage"
out.mkdir(exist_ok=True)

def checked(args):
    result = subprocess.run(list(map(str, args)), capture_output=True, text=True)
    if result.returncode or result.stderr.strip():
        sys.stderr.write(result.stderr)
        raise SystemExit("Coverage command failed or emitted diagnostics: " + str(args[0]))
    return result.stdout

# Shared libraries can contain different inline/template variants with identical
# names. Merging their counters together produces misleading coverage warnings.
# Select each library's own raw profiles by ELF build ID before merging.
identities = {}
groups = {}
for profile in sorted(profiles):
    signature = re.search(r"(?:^|-)([0-9]+_[0-9]+)(?:-|[.]profraw)", profile.name)
    if not signature:
        raise SystemExit("Profile filename must include LLVM %m: " + str(profile))
    key = (str(profile.parent), signature.group(1))
    if key not in identities:
        text = checked(["llvm-profdata-18", "show", "--binary-ids", profile])
        identities[key] = re.findall(r"^([a-f0-9]{40})$", text, re.M)
        if len(identities[key]) != 1:
            raise SystemExit("Expected one module ID in " + str(profile))
    groups.setdefault(identities[key][0], []).append(profile)

manifest = {}
for name in ["libes2panda-lib.so", "libes2panda-public.so", "libarkruntime.so", "libarkcompiler.so"]:
    library = build / "lib" / name
    notes = checked(["llvm-readelf-18", "-n", library])
    match = re.search(r"Build ID: ([a-f0-9]+)", notes)
    if not match:
        raise SystemExit("Missing build ID: " + str(library))
    selected = groups.get(match.group(1), [])
    if not selected:
        raise SystemExit("No matching profiles: " + name)
    inputs = out / (name + ".profiles.txt")
    inputs.write_text("".join(str(path) + "\n" for path in selected))
    data = out / (name + ".profdata")
    checked(["llvm-profdata-18", "merge", "-sparse", "-j=4", "-f", inputs, "-o", data])
    arguments = [library, "-instr-profile=" + str(data)]
    (out / (name + ".txt")).write_text(checked(["llvm-cov-18", "report", *arguments]))
    (out / (name + ".summary.json")).write_text(checked(["llvm-cov-18", "export", *arguments, "--summary-only"]))
    manifest[name] = {"build_id": match.group(1), "profiles": len(selected)}
    print(name, len(selected), "matching profiles", flush=True)
(out / "modules.json").write_text(json.dumps(manifest, indent=2) + "\n")
print("Module-specific coverage reports:", out)
PY
