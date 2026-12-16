# Method-resolution fixtures

Each test exercises the declared hierarchy and method bodies at runtime.
Dispatch selects an exact prototype, including the result. An overload that
takes a wider parameter cannot satisfy a narrower abstract method or replace
a narrower default. Modules use explicit imports.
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

`methodres47` supplies the parameter and result classes of native methods only
at compile time. Linking the subclass and dispatching an unrelated method must
succeed without resolving those classes.

`bridge_superclass_first_dispatch` retains the frontend runtime test of the same
name. `ObjectChild` is compiled against `parent-view`, where the earlier
`Parent.read` takes `Token`. The runtime loads the original `Parent.read(Object)`
and the original subclass implementations. `MarkChild` is compiled against the
real parent. Dispatch through `Parent` reaches its own
`read(Object)` on a `MarkChild`. Dispatch through `MarkEntry<Token>` reaches
the bridge for `read(Mark)` and calls `MarkChild.read(Token)`.

In methodres20, methodres24, methodres34 and methodres43, the caller compiles
against a default for the narrow method. The replacement makes that method
abstract. The wider overload remains callable through its own prototype.

In `bridge_substituted_explicit_override` the children compile against
`read(B)`. The caller sees the first overload of each parent. At runtime
both overloads exist. Only `read(T)` has the same descriptor as the child's
`read(A)`, so the order of the parent declarations matters at the call site.

In `inherited_property_setters`, `Derived` compiles against the getter in
`Base`, and `Holder` against the getter in `Derived`. Both interfaces have
setters at runtime. The test exercises a write through the base interface.

`overload_interface_2` retains the original `A<T>`, `B<R>`, `C` and `Impl` hierarchy
and the two direct-call assertions. `Impl` is compiled against the interface API
before `foo` was added. The runtime loads the interfaces with `foo`.
Both original single-unit frontend inputs now reside under
`frontend/test/ast/compiler/ets/`, where they check the intended bridge-conflict
diagnostic. Their runtime assertions are also kept there for comparison.

`add_corert_project_test` lists only actual runtime projects. Other projects are
copied for dependency checking and cannot silently provide runtime definitions.
Source copies are build dependencies rather than CMake configure dependencies,
so editing a fixture does not rebuild native frontend targets.
