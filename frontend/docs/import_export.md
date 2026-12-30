# Import and export in the frontend

## Compilation units

A module has one top-level scope. A file can declare a stable binary name
with `module my.component`. See [module configuration](../../runtime/docs/import-export.md)
for the source list, import forms and binary descriptors.

Each named module has one root. The root can list ordered parts with
`module my.component with "./view.ets", "./render.ets";`. Both files
start with `module my.component part`. To migrate a module that relied
on automatic grouping, move its imports and external re-exports to the
root and list the parts in the intended source order.

`ProjectSources` indexes roots by declared name. It excludes parts from
the compiler's output list, including when a source pattern selects them.
The parser reads the root's imports, the listed bodies, then the root body
into one AST. Each item retains its physical source for diagnostics and
relative paths. Overload order and initialization follow that sequence.
The dependency file includes the parts even if the build lists only the root.

A relative import resolves to a root file. A directory needs an index file.
A part cannot serve as an import target, a re-export source or an
`initModule` target. Declaration modules follow the same rules.

This replaces the previous grouping of files with a common header in path
order. It extends the preview grammar with explicit part lists. See
[decision 95](../../OPEN_LANGUAGE_QUESTIONS.md#95-what-does-it-mean-to-split-a-module-into-files).

## Implicit imports

Every module implicitly imports all exported entities from essential kernel packages of the standard library.
All entities from these packages are accessible as simple names, like the console variable.
The runtime packages are part of the boot library but not the source prelude. Import public runtime APIs explicitly,
for example `import { Type } from "arkruntime"` or `import { memory } from "arkruntime/unsafe"`.

```
// Hello, world! module
function main() {
  console.log("Hello, world!")
}
```

The binder builds one shared prelude scope from the named exports of these modules.
Source declarations and explicit imports take precedence over the prelude.
Two declarations in the same scope still have to obey its redeclaration rules.

A class named `String` shadows the standard class in its module. While `std`
is visible, `std.core.String` still selects the standard class. An explicit
`import * as Core from std.core` also provides `Core.String` inside a scope
that declares its own `std`. Once lookup finds a name, a wrong kind or a missing
member is an error. Lookup never retries in an outer scope.

Language operations retain their standard meanings. For example, declaring
`Array` affects a written `Array<T>` and leaves `T[]` unchanged.

## 4. Local and imported names

Each scope maps names to variables and has one lexical parent. The global
scope tracks imported names in `foreignBindings_`. An import can therefore
share the producer's variable without making it part of the importer's
public interface.

For example, if `b` imports `a.x`, a consumer of `b` cannot import `x` from
`b` unless `b` also exports it. An explicit re-export can expose `a.x` under
a different name without introducing a local variable.

## 5. Import directives

Imports and re-exports accept a quoted locator or a dotted module name.
The [preview grammar](../../runtime/plugins/ets/doc/spec/13_modules.rst)
requires a string literal after `from`. This compiler also accepts exact
module requests and the `import module` form.

```text
moduleRequest = StringLiteral | Identifier ('.' Identifier)*
moduleImport  = 'import' 'module' moduleRequest
```

A quoted locator can select a file, an alias, a package entry or a declared
module. A dotted name requests exactly that declared module. The parser
resolves it independently of lexical bindings. For example, a variable
called `graphics` has no effect on `import { Point } from graphics.geometry`.
That import introduces only `Point`. It needs no module called `graphics`.

For an exact request the compiler checks the selected source roots, an
explicit dependency or path mapping for the name, then the module indexes
of configured binaries. A binary must list the requested entry. Its
declaration must name the same module. A lone binary entry, a package
index or a file name cannot supply a missing declaration. Multiple paths
to one binary agree. Competing binaries require a provider choice.

A name and a locator selecting the same root share one program. A `type`
import restricts how the local binding can be used.

| Form | Local binding |
|---|---|
| `import { Point } from graphics.geometry` | The exported `Point` |
| `import { Point } from "./geometry"` | The same declaration if the file declares `graphics.geometry` |
| `import { Point as P } from "./geometry"` | The same declaration under `P` |
| `import * as Geo from "./geometry"` | The module's exports under `Geo` |
| `import module graphics.geometry` | Its exports under `graphics.geometry` |
| `import module "./geometry"` | Its exports under the name in the module header |
| `import P from "./geometry"` | The default export under `P` |
| `import { default as P } from "./geometry"` | The same default export |
| `import type { Point } from "./geometry"` | The type `Point` |

`ImportDeclaration` owns the source operand and its specifiers. It refers
to the selected program without copying provider data. During binding,
`Binder::GetExternalProgram` checks whether a selected declaration now has
an implementation in the same compilation. This also works when a cycle
makes the declaration available first.

### Qualified imports

```ets
import module graphics.geometry
import module graphics
import * as G from graphics
```

The first line alone makes `graphics.geometry.Point` available when
the child exports `Point`. It works even without a parent module.
The second and third lines both require the parent and expose its
exports, for example `graphics.version()` and `G.version()`.
Only an export of `geometry` by the parent can make `G.geometry` work.

`import module` requires a module header, including for a quoted locator.
A structural prefix cannot be used as a value, called or exported. An
export of a real module exposes its own public bindings. Paths added by
the importer stay local. The current module's own name also qualifies
its public bindings. The prelude provides standard paths such as
`std.core.Int`.

The scope pass installs module aliases early enough for cyclic imports.
`Binder::BindImports` collects the paths in each module before resolving
their common prefixes. A prefix can extend a module or namespace that
owns that name. A binding to an unrelated owner conflicts even when a
later selector would distinguish the two. The checker builds the member
map on first use and retains the original member variables. See
[the path rules](../../OPEN_LANGUAGE_QUESTIONS.md#97-how-do-qualified-paths-namespaces-and-module-identities-interact)
and [executable examples](../test/options/modules.py).

The binder checks defining names across required modules, including
unexported namespace records. A project build also checks every module
it will emit. An unused provider in a search path cannot conflict with
a namespace in a single-file build. Distinct declaration roots for one
module conflict even if they export disjoint names. Use a single root
with ordered declaration parts. A standalone contract can accompany
one source or binary provider.

## 6. Exported declarations and export directives

### 6.1. Exported declarations

`export class Point {}` publishes the class under its declared name.
A private declaration remains visible to all parts of its own module.
An imported binding needs an explicit export to become public.

### 6.2. Default export

A module can supply one default export. `import P from graphics.geometry`
selects it under the local name `P`. A bare identifier in
`export default value` forwards a binding. An expression such as
`export default make()` runs at that statement's position in the body.

### 6.3. Single export

`export v` names a local declaration. The binder resolves the name after
the module's declarations and imports are available.

### 6.4. Selective export

```ets
import { Point } from graphics.geometry
function make(): Point { return new Point() }
export { Point, make as create }
```

A consumer can select `Point` and `create`. The latter retains the
declaration of `make`. Neither the alias in the export list nor the
consumer's choice of local name creates a second function.

`ExportNamedDeclaration` owns its specifiers. Each stores the local
reference and an optional published name. `ImportExportDecls` records
the written exports per module or namespace during top-level lowering.
`Binder::ValidateExports` resolves those references and checks duplicate
or missing bindings. Declaration generation uses the local bindings to
retain paths needed by public signatures and explicit exports.

### 6.5. Re-export

A re-export forwards an export from another module. For example, these
three modules expose the same function under two names.

```ets
// source.ets
export function add(a: int, b: int): int { return a + b; }

// middle.ets
export {add as sum} from "./source"

// caller.ets
import {sum} from "./middle"
```

The selective directive introduces neither `add` nor `sum` into the lexical
scope of `middle.ets`. A private function named `sum` there can have its
own implementation. Callers importing `sum` still get `source.add`.

`ReExportDeclaration` owns its `ImportDeclaration`, which owns the
specifiers. A structural walk visits each of these nodes. The binder handles
the enclosing export and skips ordinary import binding for its child.
`Binder::ValidateExports` resolves the selected names and checks for ambiguity.
`ExportLookup::Find` follows a module and requested name through aliases and wildcard
exports. An explicit export takes precedence over a wildcard. Reaching the
same declaration along several paths does not introduce an ambiguity.

Import binding shares wildcard targets and successful wildcard lookups for
the duration of `Binder::BindImports`. The key is the target program and
the requested export name. A path through an alias can depend on an import
that is still being bound. Such paths, misses and cycle detection stay local
to the lookup. Every importer checks its own local name and reports errors
at its own source location. Re-export validation still checks unused names.

A namespace re-export such as `export * as ns from "./source"` also
leaves the forwarding module's scope alone. Its specifier owns the namespace
binding used for export lookup. Code in that module can use `ns` if it
imports or declares the name separately. A same-named local has no effect
on what a consumer imports. See [question 87](../../OPEN_LANGUAGE_QUESTIONS.md#87-should-a-namespace-re-export-introduce-a-local-name).

### 6.6. Type exports

In addition to export that is attached to some declaration, a programmer can use the export type directive in order to do
the following:

* Export as a type a particular class or interface already declared; or
* Export an already declared type under a different name.

   ```
   class TestClass {}

   export type {TestClass}
   ```


The export type directive supports renaming.

   ```
   export type {TestClass as tc}
   ```


Since the export type directive only support exporting types, a compile time error will be thrown if anything else is exported in such way:

    ```
    let msg = "hello"
    function foo(): void {}

    export type {msg} //a CTE will be thrown here, since msg is not a type but a variable
    export type {foo}
    ```

A brief description about how it works currently:

* The keyword *type* is parsed in the *Parser::ParseMemberModifiers* method
* The export type directive uses the selective export syntax, which means it is parsed in the *Parser::ParseExport* method, which calls the *Parser::ParseNamedSpecifiers* method later to parse the specifiers
* Just like the selective export, it uses the *ImportExportDecls* visitor to handle its logic:

    * The checking of the exported types is handled in the *ImportExportDecls::VerifyTypeExports* and *ImportExportDecls::HandleSimpleType* methods
    * Compile time errors are thrown if the program element to be exported is not a type
    * Similarly, an error is thrown if something is being exported twice, for example once as a type and once as an export declaration
