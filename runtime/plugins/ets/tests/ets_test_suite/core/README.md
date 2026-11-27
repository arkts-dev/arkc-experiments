# Method-resolution fixtures

These tests preserve the source classes, interfaces, inheritance edges, method
contracts, method bodies and runtime assertions of the original fixtures. Types
that previously shared a file now use separate modules and explicit imports.
Each concrete namespace belongs to its own module; namespaces from different
modules are never merged. Class and interface names stay the same throughout a
test, including its dependency declarations.

`old`, `new` and `local` contain runtime definitions. The runtime loads new
versions before old versions, then the caller. A source filename identifies a
module, so the old and new versions of that module have matching filenames.
`contracts.ets` contains interfaces and parameter classes; `implementation.ets`
and `subclass*.ets` separate classes from the requirements or superclass methods
introduced by a replacement module.

The `*-view` directories describe an earlier dependency API, before the tested
methods were added. They retain the inheritance edges and are used only when
compiling dependent modules. They are never runtime inputs. This allows the
runtime tests to retain invalid combinations of separately compiled artifacts
that the frontend now rejects when all declarations are checked together.

Some callers also need an earlier API that exposes a concrete method before an
abstract redeclaration. The `*-api` directories preserve the remaining method
signatures and modifiers; the differences are:

| Test | Compile-only earlier declaration | Runtime declaration |
| --- | --- | --- |
| methodres12 | `test2.A.m` is concrete | `test2.A.m` is abstract |
| methodres15 | `test1.I2.m` and `test2.I2.m` are defaults | Both methods are abstract |
| methodres17 | `test1.A.m`, `test4a.A.m` and `test4b.A.m` are concrete | These methods are abstract |
| methodres41 | `test5.I1.m` is a default | `test5.I1.m` is abstract |

`methodres45/contract-view` likewise describes the interfaces before their
methods were added. Its runtime still loads the original abstract redeclaration
in `I2` and the original empty replacement class `C`.

`bridge_superclass_first_dispatch` retains the frontend runtime test of the same
name. `ObjectChild` is compiled against `parent-view`, where the earlier
`Parent.read` takes `Token`. The runtime loads the original `Parent.read(Object)`
and the original subclass implementations. `MarkChild` is compiled against the
real parent. The original six assertions exercise the resulting difference in
dispatch through `Parent`, `MarkEntry<Token>` and `ObjectEntry<Token>`.

`overload_interface_2` retains the original `A<T>`, `B<R>`, `C` and `Impl` hierarchy
and the two direct-call assertions. `Impl` is compiled against the interface API
before `foo` was added; the runtime loads the original interfaces with `foo`.
Both original single-unit frontend inputs now reside under
`frontend/test/ast/compiler/ets/`, where they check the intended bridge-conflict
diagnostic. Their runtime assertions are also kept there for comparison.

`add_corert_project_test` lists only actual runtime projects. Other projects are
copied for dependency checking and cannot silently provide runtime definitions.
Source copies are build dependencies rather than CMake configure dependencies,
so editing a fixture does not rebuild native frontend targets.
