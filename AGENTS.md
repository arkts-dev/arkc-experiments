# Static ArkTS monorepo

First-party source roots are `runtime/` (formerly static_core) and `frontend/` (formerly ets2panda). Read the nearest component guide before source edits. Preserve runtime bytecode/ABI and frontend public/plugin interfaces.

Build: `./setup.sh`, then `./build.sh`. The default FastVerify build has no coverage instrumentation; coverage requires an explicit separate build. Keep the default flags in `build-options.json`. Tests: `./test.sh brief` or `./test.sh full`. CTS version is 7.0. The JS interop and hybrid backend is retired. Native APIs required by ArkUI3 remain supported.

ArkUI3 source workload and integration tooling live in `runtime/tests/arkui3/`. Downloaded dependencies, SDKs, build products and reports are ignored, under `runtime/third_party/`, `.venv/` and `build/`. Do not reintroduce source references to the original sibling repositories.

Frontend coverage cleanup must retain both stackless and stackful modes, binary metadata, and comparable selectively disabled or switchable features, including their mode-specific branches and supporting code, even when the coverage workload leaves them uncovered. Coverage is evidence, not feature-removal authority. Trace callers and workload provenance; an execution solely from a unit test does not establish production use. Document the compatibility impact of proposed feature removals.

Frontend cleanup uses dependency batches: remove consumers, wiring and stale includes together, regenerate/build once, then run focused frontend and interpreter checks before committing. Periodically sweep touched files for unused includes. Finish every configure/object/library build before running language suites or apps; never rebuild or reconfigure concurrently with their execution. For frontend dead-code cleanup, do not run JIT or AOT tests, including final validation. CTS 7.0 runs in interpreter mode only. Do not use `./ci.sh`, `./test.sh full`, `./test.sh checker` (backend JIT/AOT), or mixed-mode Ninja aggregates for this cleanup; follow the interpreter-only commands in `README.md` under Frontend cleanup batches.

Before further component pruning, verify that libarkruntime.so has no frontend C++ source dependencies and reduce the frontend include graph with measured rebuild fan-out/build-time evidence.

Run `./test.sh names` as the fast AS/JS implementation-prefix check during frontend cleanup. Do not reintroduce retired keyword scanners or header-only AST builders without production consumers.
