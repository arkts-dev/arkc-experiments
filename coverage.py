#!/usr/bin/env python3
"""Collect the selected frontend workload into an isolated, auditable profile set."""
import argparse
import datetime
import hashlib
import json
import os
import pathlib
import re
import shlex
import shutil
import subprocess
import sys

SUITES = [
    ("astchecker", "es2panda-verifier", "astchecker", ["--filter=ast/*/ets/*"]),
    ("parser", "es2panda-verifier", "parser", ["--filter=*/ets/*"]),
    ("warnings", "es2panda-verifier", "ets-warnings-tests", []),
    ("srcdumper", "run-srcdumper", "srcdumper", []),
    ("checker", "checker", "compiler_checker_suite", []),
    ("runtime", "panda-int", "ets-runtime", []),
    ("func", "panda-int", "ets-func-tests", []),
    ("common", "panda-int", "unit-tests", []),
    ("cts-interpreter", "panda-int", "ets-cts-7.0", []),
]
TARGETS = [
    "ets_test_suite_core", "ets_test_suite_unions",
    "ets_test_suite_functions", "ets_test_suite_object_literal",
    "ets_test_suite_linker", "ets_tests_equals", "ets_tests_any_never",
]
CI_STEPS = ["build", "full", "plugin", "linker", "probes", "jit-smoke",
            "aot-smoke", "arkui3-sdk", "arkui3"]
MODULES = ["libes2panda-lib.so", "libes2panda-public.so"]
EXCLUSIONS = {
    "cpp-unit-tests": "No Ninja tests/gtests or C++ unit-test runner is invoked.",
    "frontend-c-api-tests": "Includes recheck: its C plugin calls es2panda_GetImpl and AstNodeRecheck.",
    "interop-and-declgen-tests": "No interop, hybrid, or declaration-generator suite is invoked.",
    "lsp-tests": "No LSP suite or test executable is invoked.",
}
RETENTION = ["Stackful execution is outside verification and cannot be assessed from these profiles.",
             "Coverage alone is not proof that a core-language path is removable."]


def now():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()


def write_json(path, value):
    temporary = path.with_suffix(path.suffix + ".tmp")
    temporary.write_text(json.dumps(value, indent=2) + "\n")
    temporary.replace(path)


def checked(argv, cwd, env=None):
    result = subprocess.run(list(map(str, argv)), cwd=cwd, env=env,
                            capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(f"Command failed ({result.returncode}): {argv}\n{result.stderr}")
    return result.stdout


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            result.update(block)
    return result.hexdigest()


def artifact_paths(build):
    paths = [p for p in (build / "bin").iterdir() if p.is_file()]
    paths += [p for p in (build / "lib").glob("*.so*") if p.is_file()]
    paths += [p for p in (build / "plugins/ets").glob("etsstdlib*.abc") if p.is_file()]
    return sorted(set(paths))


def fingerprints(build):
    return {str(p.relative_to(build)): digest(p) for p in artifact_paths(build)}



def source_ids(root):
    paths = ["frontend", "runtime", "build-options.json", "build.sh"]
    return {path: checked(["git", "rev-parse", "HEAD:" + path], root).strip()
            for path in paths}


def record_ci_input(root, build):
    destination = root / "build/ci/source-input.json"
    destination.parent.mkdir(parents=True, exist_ok=True)
    write_json(destination, {
        "commit": checked(["git", "rev-parse", "HEAD"], root).strip(),
        "source_ids": source_ids(root),
        "dirty": checked(["git", "status", "--porcelain"], root),
        "build": str(build), "captured_at": now(),
        "basis": "Recorded by ci.sh before the build.",
    })


def gate(root):
    path = root / "build/ci/status.tsv"
    rows = [line.split("\t") for line in path.read_text().splitlines() if line]
    if [row[0] for row in rows] != CI_STEPS or any(row[1] != "0" for row in rows):
        raise RuntimeError("Main CI is not completely green; collection is gated.")
    inputs = json.loads((root / "build/ci/source-input.json").read_text())
    if inputs["dirty"].strip() or inputs["source_ids"] != source_ids(root):
        raise RuntimeError("CI source inputs differ from the committed collection sources.")
    if pathlib.Path(inputs["build"]).resolve() != root / "build/default":
        raise RuntimeError("CI did not validate the canonical collection build.")
    result = json.loads((root / "build/arkui3-ci/results.json").read_text())
    if result.get("ark_unchanged") is not True or not result.get("results"):
        raise RuntimeError("ArkUI3 validation has not completed with unchanged binaries.")
    if any(row["status"] != "passed" for row in result["results"]):
        raise RuntimeError("ArkUI3 has failed checks.")
    finished = datetime.datetime.fromisoformat(result["finished"]).timestamp()
    if any(p.stat().st_mtime > finished for p in artifact_paths(root / "build/default")):
        raise RuntimeError("Build artifacts were modified after the CI application check.")
    # A green summary is not permission to run concurrently with another main CI.
    processes = checked(["ps", "-eo", "pid=,args="], root).splitlines()
    for line in processes:
        fields = line.strip().split(None, 1)
        if len(fields) != 2:
            continue
        try:
            cwd = pathlib.Path("/proc") / fields[0] / "cwd"
            same_repo = cwd.resolve() == root
        except OSError:
            continue
        if same_repo and re.search(r"(?:^| )bash (?:\./|.*/)ci[.]sh(?: |$)", fields[1]):
            raise RuntimeError("Main CI is still live; wait for it to terminate.")
    return {"steps": dict(rows), "arkui3_checks": len(result["results"]), "source_input": inputs}


def plan(root, build, out, jobs):
    python = root / ".venv/bin/python"
    runner = root / "runtime/tests/tests-u-runner-2/main.py"
    commands = []
    for label, workflow, suite, extra in SUITES:
        argv = [python, "-B", runner, workflow, suite,
                f"--processes={jobs}", "--force-generate", "--enable-time-report",
                "--detailed-report", f"--build={build}",
                f"--stdlib={build}/plugins/ets/etsstdlib.abc",
                f"--work-dir={out}/work/{suite if label == 'cts-interpreter' else label}", *extra]
        commands.append({"label": label, "argv": list(map(str, argv))})
    commands.append({"label": "plugin-and-probes",
                     "kind": "recorded-ninja-custom-actions",
                     "argv": ["ninja", "-C", str(build), "-t", "commands", *TARGETS]})
    commands.append({"label": "apps", "argv": [
        str(python), str(root / "runtime/tests/arkui3/build-arkui3-apps.py"),
        "--clean", "--run-tests", "--native", "--output", str(out / "apps")]})
    commands = commands[-2:-1] + commands[:-2] + commands[-1:]
    return {"created": now(), "repo": str(root), "build": str(build), "out": str(out),
            "commands": commands, "fixture_targets": TARGETS,
            "exclusions": EXCLUSIONS, "retention": RETENTION,
            "note": "ArkUI3 production C API compilation is included; C API test suites are excluded."}


def audit_fixture_commands(root, build):
    text = checked(["ninja", "-C", build, "-t", "commands", *TARGETS], root)
    lines = list(dict.fromkeys(text.splitlines()))
    forbidden = [line for line in lines
                 if "--gtest" in line or "_gtest_output.txt" in line
                 or "--plugins=e2p_test_plugin" in line
                 or re.search(r"(?:^|&&\s*)\S*/bin/(?:declgen_ets2ts|es2panda_lsp)(?:\s|$)", line)
                 or re.search(r"(?:^|&&\s*)\S*/bin-gtests?/", line)
                 or re.search(r"(?:^|&&\s*)\S*/tools/es2panda/test/unit/", line)]
    if forbidden:
        raise RuntimeError("Forbidden test dependency in selected targets:\n" + "\n".join(forbidden))
    database = json.loads(checked(["ninja", "-C", build, "-t", "compdb", "CUSTOM_COMMAND"], root))
    scopes = [build / "plugins/ets/tests/ets_test_suite" / name
              for name in ["core", "unions", "any", "functions", "object_literal", "linker"]]
    scopes += [build / "plugins/ets/tests" / name for name in ["equals", "any_never"]]
    selected = set(lines)
    owned = {}
    for item in database:
        output = pathlib.Path(item["output"])
        output = output if output.is_absolute() else build / output
        if item["command"] in selected and any(output.is_relative_to(scope) for scope in scopes):
            owned.setdefault(item["command"], []).append(str(output))
    actions = [{"argv": ["bash", "-c", command], "outputs": owned[command]}
               for command in lines if command in owned]
    compiler = re.escape(str(build / "bin/es2panda"))
    is_compile = lambda command: re.search(r"(?:^|&&\s*)" + compiler + r"\s", command)
    expected = {command for command in lines if is_compile(command)}
    actual = {row["argv"][2] for row in actions if is_compile(row["argv"][2])}
    if not expected or expected != actual:
        raise RuntimeError("Selected frontend fixture commands are missing from the action replay.")
    scripts = {}
    for action in actions:
        for token in shlex.split(action["argv"][2]):
            path = pathlib.Path(token)
            if token.endswith(".sh") and path.is_absolute() and path.is_file():
                content = path.read_text()
                if re.search(r"--gtest|bin-gtests?|e2p_test_plugin|/test/unit/", content):
                    raise RuntimeError("Forbidden test entry in action script: " + str(path))
                scripts[str(path)] = digest(path)
    return text, actions, scripts


def collect(root, build, out, jobs, resume=False):
    acceptance = gate(root)
    dirty = checked(["git", "status", "--porcelain"], root)
    if dirty.strip():
        raise RuntimeError("Commit the working tree before collecting coverage.")
    if out.exists() and not resume:
        raise RuntimeError("Output already exists; use a fresh output directory or resume.")
    commands = plan(root, build, out, jobs)
    dependency_commands, actions, action_scripts = audit_fixture_commands(root, build)

    completed = set()
    if resume:
        manifest = json.loads((out / "manifest.json").read_text())
        if manifest.get("complete"):
            raise RuntimeError("Collection is already complete.")
        if manifest["repo"] != str(root) or manifest["build"] != str(build):
            raise RuntimeError("Collection repository/build differs.")
        if manifest["source_ids"] != source_ids(root):
            raise RuntimeError("Collection sources changed; cannot resume.")
        before = json.loads((out / "hashes-before.json").read_text())
        if before != fingerprints(build):
            raise RuntimeError("Collection binaries changed; cannot resume.")
        recorded_scripts = json.loads((out / "action-script-hashes.json").read_text())
        if recorded_scripts != action_scripts:
            raise RuntimeError("Fixture scripts changed; cannot resume.")
        recorded_actions = json.loads((out / "fixture-actions.json").read_text())
        if recorded_actions != actions:
            raise RuntimeError("Fixture actions changed; cannot resume.")
        old_runs = manifest["runs"]
        expected_labels = [item["label"] for item in commands["commands"]]
        if [row["label"] for row in old_runs] != expected_labels[:len(old_runs)]:
            raise RuntimeError("Recorded stages are not a prefix of the selected plan.")
        for record in old_runs:
            if "finished" not in record and record.get("pid"):
                if (pathlib.Path("/proc") / str(record["pid"])).exists():
                    raise RuntimeError("Collection stage may still be running.")
        while len(completed) < len(old_runs) and old_runs[len(completed)].get("exit") == 0:
            completed.add(old_runs[len(completed)]["label"])
        if len(old_runs) > len(completed) + 1:
            raise RuntimeError("Only a failed terminal stage can be resumed.")
        for item in commands["commands"]:
            if item["label"] in completed and item["label"] != "plugin-and-probes":
                previous = next(row for row in old_runs if row["label"] == item["label"])
                if previous["argv"] != item["argv"]:
                    raise RuntimeError("Passed stage command changed: " + item["label"])
        archive = out / "discarded" / now().replace(":", "-")
        archive.mkdir(parents=True)
        shutil.copy2(out / "manifest.json", archive / "manifest.json")
        for record in old_runs[len(completed):]:
            label = record["label"]
            work = next((pathlib.Path(arg.split("=", 1)[1]) for arg in record.get("argv", [])
                         if arg.startswith("--work-dir=")), out / "work" / label)
            if not work.is_relative_to(out / "work"):
                raise RuntimeError("Recorded work directory is outside the collection.")
            paths = [pathlib.Path("profiles") / label,
                     pathlib.Path("logs") / (label + ".log"), work.relative_to(out)]
            if label == "apps":
                paths.append(pathlib.Path("apps"))
            for relative in paths:
                path = out / relative
                if path.exists():
                    target = archive / relative
                    target.parent.mkdir(parents=True, exist_ok=True)
                    shutil.move(path, target)
        manifest["runs"] = old_runs[:len(completed)]
        manifest["commands"] = commands["commands"]
        manifest.setdefault("continuations", []).append({
            "started": now(), "commit": checked(["git", "rev-parse", "HEAD"], root).strip(),
            "collector_sha256": digest(pathlib.Path(__file__)),
            "discarded_attempt": str(archive.relative_to(out)),
            "retained_stages": sorted(completed),
        })
        shutil.copy2(pathlib.Path(__file__), archive / "resuming-coverage.py")
        write_json(out / "manifest.json", manifest)
    else:
        out.mkdir(parents=True)
        (out / "logs").mkdir()
        (out / "profiles").mkdir()
        (out / "snapshot/lib").mkdir(parents=True)
        manifest = {**commands, "acceptance": acceptance, "runs": [], "complete": False,
                    "commit": checked(["git", "rev-parse", "HEAD"], root).strip(),
                    "source_ids": source_ids(root), "collector_sha256": digest(pathlib.Path(__file__))}
        before = fingerprints(build)
        (out / "fixture-dependency-commands.txt").write_text(dependency_commands)
        write_json(out / "fixture-actions.json", actions)
        write_json(out / "action-script-hashes.json", action_scripts)
        write_json(out / "hashes-before.json", before)
        shutil.copy2(build / "CMakeCache.txt", out / "snapshot/CMakeCache.txt")
        shutil.copy2(root / "build-options.json", out / "snapshot/build-options.json")
        shutil.copy2(pathlib.Path(__file__), out / "snapshot/coverage.py")
        for name in MODULES:
            shutil.copy2(build / "lib" / name, out / "snapshot/lib" / name)
        extras = []
        for artifact in ["bin/es2panda", "bin/es2panda_stdlib_compiler",
                         "bin/declgen_ets2ts", "bin/dependency_analyzer",
                         "lib/libdependency_analyzer_lib.so", "lib/libes2panda_lsp.so"]:
            if artifact not in before:
                continue
            snapshot = pathlib.Path("snapshot/extra") / artifact
            (out / snapshot).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(build / artifact, out / snapshot)
            if digest(out / snapshot) != before[artifact]:
                raise RuntimeError("Frontend image changed during snapshot: " + artifact)
            extras.append({"artifact": artifact, "snapshot": str(snapshot),
                           "sha256": before[artifact], "matched_initial_manifest": True})
        write_json(out / "extra-frontend-images.json", extras)
        write_json(out / "manifest.json", manifest)
    env = os.environ.copy()
    env.update({
        "ARKCOMPILER_RUNTIME_CORE_PATH": str(root / "runtime"),
        "ARKCOMPILER_ETS_FRONTEND_PATH": str(root / "frontend"),
        "PANDA_BUILD": str(build), "ARKC_BUILD": str(build),
        "WORK_DIR": str(out / "work"),
        "CFG_PATH": str(root / "runtime/tests/tests-u-runner-2/cfg"),
        "ARKC_COLLECT_PROFILES": "1", "BUILD_JOBS": str(jobs),
        "PATH": str(root / ".venv/bin") + os.pathsep + env.get("PATH", ""),
    })

    def execute(label, argv, profile=True):
        directory = out / "profiles" / label
        directory.mkdir()
        current = env.copy()
        current["LLVM_PROFILE_FILE"] = str(directory / "%4m.profraw") if profile else os.devnull
        record = {"label": label, "argv": list(map(str, argv)), "started": now(),
                  "profile": current["LLVM_PROFILE_FILE"]}
        manifest["runs"].append(record)
        write_json(out / "manifest.json", manifest)
        print(f"Running {label}; log: {out / 'logs' / (label + '.log')}", flush=True)
        with (out / "logs" / (label + ".log")).open("w") as log:
            process = subprocess.Popen(record["argv"], cwd=root, env=current,
                                       stdout=log, stderr=subprocess.STDOUT)
            record["pid"] = process.pid
            write_json(out / "manifest.json", manifest)
            record["exit"] = process.wait()
        record["finished"] = now()
        write_json(out / "manifest.json", manifest)
        if record["exit"]:
            raise RuntimeError(f"{label} failed; collection is incomplete.")
        log_text = (out / "logs" / (label + ".log")).read_text(errors="replace")
        if re.search(r"LLVM Profile (?:Error|Warning)", log_text):
            raise RuntimeError(f"LLVM profile diagnostic in {label}; collection is unreliable.")

    # Execute the selected custom actions, including every frontend compile,
    # without asking Ninja to reconfigure or rebuild the validated toolchain.
    if "plugin-and-probes" not in completed:
        directory = out / "profiles/plugin-and-probes"
        directory.mkdir()
        action_env = env.copy()
        action_env["LLVM_PROFILE_FILE"] = str(directory / "%4m.profraw")
        record = {"label": "plugin-and-probes", "started": now(),
                  "action_file": "fixture-actions.json", "actions": len(actions),
                  "profile": action_env["LLVM_PROFILE_FILE"], "completed": 0}
        manifest["runs"].append(record)
        write_json(out / "manifest.json", manifest)
        print(f"Running {len(actions)} selected plugin/probe actions", flush=True)
        for index, action in enumerate(actions):
            with (out / "logs" / f"action-{index:04d}.log").open("w") as log:
                result = subprocess.run(action["argv"], cwd=root, env=action_env,
                                        stdout=log, stderr=subprocess.STDOUT)
            record["completed"] = index + 1
            if result.returncode:
                record.update({"exit": result.returncode, "failed_action": index, "finished": now()})
                write_json(out / "manifest.json", manifest)
                raise RuntimeError(f"Plugin/probe action {index} failed.")
            write_json(out / "manifest.json", manifest)
        if any(digest(pathlib.Path(path)) != value for path, value in action_scripts.items()):
            raise RuntimeError("A test action script changed during replay.")
        record.update({"exit": 0, "finished": now()})
        write_json(out / "manifest.json", manifest)
    for item in commands["commands"][1:-1]:
        if item["label"] not in completed:
            execute(item["label"], item["argv"])
    # The app driver assigns per-target profile names inside this fresh tree.
    if "apps" not in completed:
        execute("apps", commands["commands"][-1]["argv"])
    diagnostic_logs = []
    for logs in [out / "logs", out / "apps/logs"]:
        for log in logs.glob("*.log"):
            if re.search(r"LLVM Profile (?:Error|Warning)", log.read_text(errors="replace")):
                diagnostic_logs.append(str(log))
    if diagnostic_logs:
        write_json(out / "profile-diagnostics.json", diagnostic_logs)
        raise RuntimeError("Profile diagnostics were found; collection is unreliable.")
    if source_ids(root) != manifest["source_ids"] or checked(["git", "status", "--porcelain"], root).strip():
        raise RuntimeError("Sources changed during collection; do not use these profiles for pruning.")
    after = fingerprints(build)
    write_json(out / "hashes-after.json", after)
    if before != after:
        raise RuntimeError("Build artifacts changed; do not use this collection for pruning.")
    manifest.update({"complete": True, "finished": now(), "hashes_unchanged": True})
    write_json(out / "manifest.json", manifest)
    print("Collection complete; export reports separately.", flush=True)


def report(root, out):
    manifest = json.loads((out / "manifest.json").read_text())
    if not manifest.get("complete") or manifest.get("hashes_unchanged") is not True:
        raise RuntimeError("Collection is incomplete or binaries changed.")
    profiles = sorted(set((out / "profiles").rglob("*.profraw"))
                      | set((out / "apps/profiles").rglob("*.profraw")))
    if not profiles:
        raise RuntimeError("No profiles in the selected output directories.")
    destination = out / "reports"
    destination.mkdir(exist_ok=True)
    commands = []

    def llvm(argv, output=None):
        argv = list(map(str, argv))
        if output:
            with output.open("w") as stream:
                result = subprocess.run(argv, cwd=root, stdout=stream,
                                        stderr=subprocess.PIPE, text=True)
            text = ""
        else:
            result = subprocess.run(argv, cwd=root, capture_output=True, text=True)
            text = result.stdout
        record = {"argv": argv, "exit": result.returncode, "stderr": result.stderr}
        commands.append(record)
        if result.returncode or result.stderr.strip():
            write_json(destination / "commands.json", commands)
            raise RuntimeError(f"LLVM command failed or emitted diagnostics: {argv}\n{result.stderr}")
        return text

    identities = {}
    images = {name: {"artifact": "lib/" + name, "snapshot": "snapshot/lib/" + name}
              for name in MODULES}
    extras = out / "extra-frontend-images.json"
    if extras.exists():
        for entry in json.loads(extras.read_text()):
            images[pathlib.Path(entry["artifact"]).name] = entry
    before = json.loads((out / "hashes-before.json").read_text())
    for name, entry in images.items():
        library = out / entry["snapshot"]
        if not library.is_relative_to(out / "snapshot"):
            raise RuntimeError("Snapshot image is outside the snapshot.")
        expected = before[entry["artifact"]]
        if digest(library) != expected:
            raise RuntimeError("Snapshot image changed: " + name)
        notes = llvm(["llvm-readelf-18", "-n", library])
        match = re.search(r"Build ID: ([a-fA-F0-9]+)", notes)
        if not match:
            raise RuntimeError("Missing image build ID: " + name)
        identities[name] = match.group(1).lower()
    groups = {identity: [] for identity in identities.values()}
    foreign = {}
    for path in profiles:
        text = llvm(["llvm-profdata-18", "show", "--binary-ids", path])
        ids = re.findall(r"^([a-fA-F0-9]{40})$", text, re.M)
        if len(ids) != 1:
            raise RuntimeError("Expected one module ID in profile: " + str(path))
        identity = ids[0].lower()
        if identity in groups:
            groups[identity].append(path)
        else:
            foreign[identity] = foreign.get(identity, 0) + 1
    modules = {}
    exported = {}
    for name, identity in identities.items():
        selected = groups[identity]
        if not selected:
            if name in [*MODULES, "es2panda"]:
                raise RuntimeError("No matching frontend profiles for " + name)
            modules[name] = {"build_id": identity, "profiles": 0,
                             "status": "not executed; not proof of removability"}
            continue
        if identity in exported:
            modules[name] = {"build_id": identity, "profiles": len(selected),
                             "same_image_as": exported[identity],
                             "note": "Identical ELF; profiles do not distinguish executable aliases."}
            continue
        exported[identity] = name
        inputs = destination / (name + ".profiles.txt")
        inputs.write_text("".join(str(path) + "\n" for path in selected))
        data = destination / (name + ".profdata")
        llvm(["llvm-profdata-18", "merge", "-sparse", "-j=4",
              "-f", inputs, "-o", data])
        library = out / images[name]["snapshot"]
        arguments = [library, "-instr-profile=" + str(data)]
        llvm(["llvm-cov-18", "report", *arguments], destination / (name + ".txt"))
        llvm(["llvm-cov-18", "export", *arguments], destination / (name + ".json"))
        llvm(["llvm-cov-18", "export", *arguments, "--summary-only"],
             destination / (name + ".summary.json"))
        modules[name] = {"build_id": identity, "profiles": len(selected)}
    write_json(destination / "commands.json", commands)
    write_json(destination / "modules.json", {
        "modules": modules, "foreign_modules_not_merged": foreign,
        "source_commit": manifest["commit"], "source_ids": manifest["source_ids"],
        "exporter_sha256": digest(pathlib.Path(__file__)), "profile_count": len(profiles),
        "exclusions": EXCLUSIONS, "retention": RETENTION,
        "reliability": "All LLVM commands exited zero with empty stderr.",
    })
    print("Frontend reports: " + str(destination), flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["plan", "collect", "resume", "report", "record-ci-input"])
    parser.add_argument("--repo", type=pathlib.Path,
                        default=pathlib.Path(__file__).resolve().parent)
    parser.add_argument("--out", type=pathlib.Path, default=pathlib.Path("build/frontend-baseline"))
    parser.add_argument("--jobs", type=int, default=24)
    parser.add_argument("--ci-build", type=pathlib.Path, help=argparse.SUPPRESS)
    args = parser.parse_args()
    root = args.repo.resolve()
    build = root / "build/default"
    out = (args.out if args.out.is_absolute() else root / args.out).resolve()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    if not out.is_relative_to(root / "build") or out == root / "build":
        parser.error("Output must be a separate directory under this repository's build/")
    if out.is_relative_to(build) or build.is_relative_to(out):
        parser.error("Output must be separate from the canonical build")
    if not (root / "frontend").is_dir() or not (root / "runtime").is_dir():
        parser.error("--repo must identify the ArkC source checkout")
    if args.action == "record-ci-input":
        record_ci_input(root, args.ci_build.resolve() if args.ci_build else build)
    elif args.action == "plan":
        print(json.dumps(plan(root, build, out, args.jobs), indent=2))
    elif args.action in ("collect", "resume"):
        collect(root, build, out, args.jobs, resume=args.action == "resume")
    else:
        report(root, out)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, OSError, ValueError, KeyError) as error:
        print(str(error), file=sys.stderr)
        sys.exit(1)
