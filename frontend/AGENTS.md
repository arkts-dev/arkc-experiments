# ets2panda Frontend Agent Guide

This file defines repository-wide rules for AI/code agents working in `ets2panda`.
Use it together with the closest component-level `AGENTS.md`; when rules differ, the closest component guide applies for that scope.

## Language references

- Technical preview releases: <https://gitcode.com/igelhaus/arkcompiler_runtime_core/releases/>.
- For behavior changes, compare the specification, implementation, and regression tests. Describe discrepancies explicitly in the change.

## Hard Review Gates

The patch is blocked if any of the following is true:

- No tests are included for behavior changes.
- Existing assertions are removed (`ES2PAND_ASSERT`, `arktest.assert*`, similar).

## Reviewer Checklist

- Document intentional language behavior changes and cover their diagnostics with regression tests.
- Avoid hard-coded AST/type pattern checks (`Is<Node>`, `Is<Type>`) unless a language rule requires them.
- Prefer file-local `static`/private helpers over growing large public class interfaces.
- Avoid introducing new state flags and workaround enums when a type-relation or lowering-based design is possible.
- Include tests that fully cover each behavior change.

## Core Engineering Rules

- Do not manage memory with explicit `new` / `delete`.
  - Use `std::*` containers for local structures.
  - Use arena allocation for compiler-owned objects.
- Do not bloat public interfaces when a file-local `static` helper is enough.
- Do not hardcode type names (`"escompat.Record"`, etc.) or compare types by pointers.
- Use `TypeRelation` APIs (`IsSupertypeOf`, `IsIdenticalTo`, ...) for type logic.
- Do not introduce new state flags (`CheckerStatus`, `AstNodeFlags`, `ETSObjectFlags`, ...).
- Treat frontend structures as immutable unless explicitly designed otherwise.
  - Checker and binder must not mutate AST shape.
  - Checker may only set type/variable metadata and must not create or rewrite AST structure.
  - Structural changes belong in lowering phases.
- Plugin API changes must stay minimal and intentional.
  - Avoid bloating plugin API when existing API can express the feature.
  - Any change in `public/es2panda_lib.h` must be accompanied by corresponding updates in `public/es2panda_lib.idl.erb`.

## Debugging Aids

- AST dump: `node->DumpEtsSrc()`.
- Type dump: `type->ToString()`.
- Signature dump: `sig->ToString()`.
- Dump source after a specific phase with `--dump-ets-src-after-phases=<PhaseName>`.
- Useful local tools: `ark_disasm` and `ark_asm` (build with `ninja ark_disasm` / `ninja ark_asm`; roundtrip may be incomplete in some cases).

## Build and Smoke Commands

Run from the build directory that contains `./bin`:

```bash
./bin/es2panda --extension=ets --opt-level=0 --output=out.abc fault.ets
./bin/verifier --boot-panda-files=./plugins/ets/etsstdlib.abc --load-runtimes=ets out.abc
./bin/ark --boot-panda-files=./plugins/ets/etsstdlib.abc --load-runtimes=ets --panda-files=out.abc out.abc fault.ETSGLOBAL::main
```

Run the interpreter CTS suite from the monorepo root:

```sh
./test.sh cts
```

## Test Placement

- Negative compile-time diagnostics: `test/ast/`.
- Legacy parser tests (maintain only): `test/parser/ets/`.
- Runnable positive tests with `arktest.*` assertions: `test/runtime/ets/`.

## Test Design Notes

- Keep tests minimal and focused on one root cause.
- Add runnable positive tests for runtime/verifier regressions when the original bug manifested at runtime.
- Prefer `instanceof` for runtime type checks; use `typeof` only when the feature under test is `typeof` itself.
- Avoid test patterns that can be folded by compile-time smart-cast behavior; use helper functions/lambdas to isolate runtime behavior.

## Component Guides

Use the closest `AGENTS.md` first:

- `parser/AGENTS.md`
- `lexer/AGENTS.md`
- `varbinder/AGENTS.md`
- `checker/AGENTS.md`
- `compiler/lowering/AGENTS.md`
- `compiler/core/AGENTS.md`
- `ast_verifier/AGENTS.md`
- `test/AGENTS.md`
- `public/AGENTS.md`
- `util/AGENTS.md`
- `lsp/AGENTS.md`
- `linter/AGENTS.md`
- `docs/AGENTS.md`

## Additional Docs

- Onboarding guide: `docs/frontend-onboarding.md`
- Documentation index: `docs/README.md`
