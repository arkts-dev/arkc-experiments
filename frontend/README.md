# es2panda

ArkTS/ETS frontend parser, checker, lowering pipeline, and bytecode compiler.

## Language references

- Technical preview releases: <https://gitcode.com/igelhaus/arkcompiler_runtime_core/releases/>.
- For behavior changes, compare the specification, implementation, and regression tests. Describe discrepancies explicitly in the change.

## CLI Usage

```sh
es2panda [OPTIONS] [input file] -- [arguments]
```

- Option definitions: `util/options.yaml`
- Tail argument: `input` (input file)

## Build/Run Smoke Flow

Run from a build directory that contains `./bin`:

```sh
./bin/es2panda --extension=ets --opt-level=0 --output=out.abc fault.ets
./bin/verifier --boot-panda-files=./plugins/ets/etsstdlib.abc --load-runtimes=ets out.abc
./bin/ark --boot-panda-files=./plugins/ets/etsstdlib.abc --load-runtimes=ets --panda-files=out.abc out.abc fault.ETSGLOBAL::main
```

## Running Frontend Test Suites

Run the interpreter CTS suite from the monorepo root:

```sh
./test.sh cts
```

## Debugging Aids

- AST source dump: `node->DumpEtsSrc()`
- Type dump: `type->ToString()`
- Signature dump: `sig->ToString()`
- Dump source after a phase: `--dump-ets-src-after-phases=<PhaseName>`

## Documentation

- Onboarding: `docs/frontend-onboarding.md`
- Docs index: `docs/README.md`
- Repository/component rules: `AGENTS.md`, `*/AGENTS.md`
