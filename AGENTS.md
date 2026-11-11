# Static ArkTS monorepo

First-party source roots are `runtime/` (formerly static_core) and `frontend/` (formerly ets2panda). Read the nearest component guide before source edits. Preserve runtime bytecode/ABI and frontend public/plugin interfaces.

Build: `./setup.sh`, then `./build.sh`. Coverage is mandatory; keep the flags in `build-options.json`. Tests: `./test.sh brief` or `./test.sh full`. CTS version is 7.0. JS interop and hybrid mode are disabled. Native APIs required by ArkUI3 remain supported.

ArkUI3 source workload and integration tooling live in `runtime/tests/arkui3/`. Downloaded dependencies, SDKs, build products and reports are ignored, under `runtime/third_party/`, `.venv/` and `build/`. Do not reintroduce source references to the original sibling repositories.

Frontend coverage cleanup must retain both stackless and stackful modes, including their mode-specific branches and supporting code, even when the coverage workload leaves them uncovered.

Frontend cleanup uses dependency batches: remove consumers, wiring and stale includes together, regenerate/build once, then run focused frontend and interpreter checks before committing. Periodically sweep touched files for unused includes. Reserve JIT/AOT, full CTS and full CI for final acceptance; follow the commands in `README.md` under Frontend cleanup batches.
