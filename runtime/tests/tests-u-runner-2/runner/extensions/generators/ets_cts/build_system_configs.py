# Copyright (c) 2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

import json
from functools import cached_property
from hashlib import sha256
from pathlib import Path
from typing import TypedDict

from runner.options.config import Config


class CaseConfig(TypedDict, total=False):
    package: str
    baseUrl: str
    rootDir: str
    outDir: str
    dependencies: dict[str, str]
    files: list[str]


def stdlib_interface(config: Config) -> Path:
    build_dir = config.general.build.resolve()
    if config.general.gn_build:
        build_dir /= "gen/arkcompiler/runtime_core/static_core"
    return build_dir / "plugins/ets/etsstdlib.abc.etsd"


class BuildSystemConfigs:
    def __init__(self, config: Config) -> None:
        self._config = config
        self._chapter = config.test_suite.test_root.resolve() / "24.build_system"
        self._generated_cases: set[Path] = set()

    @staticmethod
    def cache_key(source: Path, config: Config) -> str:
        chapter = config.test_suite.test_root.resolve() / "24.build_system"
        if not source.resolve().is_relative_to(chapter):
            return ""
        plugin = config.general.static_core_root / "plugins/ets"
        manifests = sorted((plugin / "tests/build-system-configs").rglob("configs.json"))
        inputs = [plugin / "stdlib-packages.txt", *manifests]
        digest = sha256()
        digest.update(Path(__file__).read_bytes())
        digest.update(str(config.general.build.resolve()).encode())
        digest.update(str(config.general.gn_build).encode())
        for path in inputs:
            digest.update(str(path.relative_to(plugin)).encode())
            digest.update(b"\0")
            digest.update(path.read_bytes())
            digest.update(b"\0")
        return digest.hexdigest()

    @cached_property
    def _plugin(self) -> Path:
        return self._config.general.static_core_root / "plugins/ets"

    @cached_property
    def _stdlib_dependencies(self) -> dict[str, dict[str, str]]:
        interface = stdlib_interface(self._config)
        lines = (self._plugin / "stdlib-packages.txt").read_text(encoding="utf-8").splitlines()
        packages = [line.split()[0] for line in lines if line.strip()]
        # Preserve the metadata fixtures' legacy module mappings, which differ
        # from the compiler defaults by this alias.
        packages = packages + ["escompat"]
        return {name: {"language": "ets", "path": str(interface), "ohmUrl": name} for name in packages}

    def generate_for_test(self, source: Path, output: Path) -> bool:
        source = source.resolve()
        if not source.is_relative_to(self._chapter):
            return False
        parts = source.relative_to(self._chapter).parts
        if len(parts) < 4 or parts[0] not in {"metadata", "binary-metadata"}:
            return False
        case_dir = output.parents[len(parts) - 4].resolve()
        if case_dir not in self._generated_cases:
            case = Path(*parts[1:3])
            manifest = self._plugin / "tests/build-system-configs" / case / "configs.json"
            specs: dict[str, CaseConfig] = json.loads(manifest.read_text(encoding="utf-8"))
            intermediate = Path(self._config.test_suite.work_dir).resolve() / "intermediate"
            intermediate = intermediate / self._chapter.name / parts[0] / case
            for name, spec in specs.items():
                target = case_dir / name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(self._render(spec, case_dir, intermediate), encoding="utf-8")
            self._generated_cases.add(case_dir)
        return True

    def _render(self, spec: CaseConfig, case_dir: Path, intermediate: Path) -> str:
        dependencies = {}
        for name, path in spec.get("dependencies", {}).items():
            path = path.replace("${CASE}", str(case_dir)).replace("${INTERMEDIATE}", str(intermediate))
            # The case manifest names the runtime output of each dependency.
            dependencies[name] = {"path": path + ".etsd" if path.endswith(".abc") else path}
        options: dict[str, str | dict[str, dict[str, str]]] = {
            "baseUrl": str(case_dir / spec.get("baseUrl", ".")),
            "cacheDir": str(case_dir / "decls"),
            "dependencies": {**dependencies, **self._stdlib_dependencies},
        }
        if "package" in spec:
            options["package"] = spec["package"]
        if "rootDir" in spec:
            options["rootDir"] = str(case_dir / spec["rootDir"])
        if "outDir" in spec:
            options["outDir"] = str(case_dir / spec["outDir"])
        result: dict[str, dict[str, str | dict[str, dict[str, str]]] | list[str]] = {"compilerOptions": options}
        if "files" in spec:
            result["files"] = [str((case_dir / path).resolve()) for path in spec["files"]]
        return json.dumps(result, indent=2) + "\n"
