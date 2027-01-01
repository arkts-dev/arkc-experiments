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

Lowercase type names follow the same rule. A type parameter `string`
hides the predefined type in `function id<string>(s: string): string`.
A parameter `int` in `function f(int: int): int` is visible in the body.
The signature still uses the enclosing type. A field named `int` requires
a receiver and does not change lexical lookup.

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
of configured [ETSD files](declaration-compilation.md#compiling-a-library).
An exact request requires an entry for that name and a matching module
declaration. A lone entry, package index or file name cannot supply a
missing declaration. Multiple paths to one interface agree. Competing
providers require an explicit choice.

A name and a locator selecting the same root share one program.
The [type modifier](#66-the-type-modifier) can mark a whole clause or an
individual specifier.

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
| `import type { Point } from "./geometry"` | The exported `Point` with the `type` modifier |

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
with ordered declaration parts.

### A declaration and its implementation

A client that loads only a standalone declaration sees exactly its API.
When the same compilation also loads the source or compiled interface of the module,
the compiler checks the two public APIs. A mismatch is an error even if
the second path is a private dependency or the caller uses only names
common to both versions.

For example, a declaration of `class Item { n: int }` allows a client
to read `item.n` but provides no constructor. An implementation with a
public constructor must publish it in the accompanying declaration.
Loading a helper that uses the implementation cannot make `new Item()`
legal for the client.

The comparison uses resolved declarations. Both providers must expose
the same named and default exports. For each export, the compiler checks
its defining module, type parameters, bases, visible members, callable
signatures in overload order, annotations and enum values. Callable
descriptors must also agree. Private implementation details, parameter
names and the order of unrelated members do not matter.

For instance, two providers may use different local names for an
imported class in a return type. They must still refer to the same class.
Conversely, `"./model"` in two different directories can select different
classes. Registering a dependency in the configuration does not load it.
The check applies once the compilation selects both providers.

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

These rules apply when building a module from source. Its ETSD records
the names selected by each wildcard, the original provider and local name
of each forwarded declaration and the ordered signatures of forwarded
functions. If `A` exports `Y` from `C`, a new `B.Y` cannot change `A.Y`.
Removing `C.Y` makes that lookup fail. A new overload in `C` is visible
through a direct import of `C`. Importing it through `A` requires rebuilding
`A`. Rebuilding also repeats the ambiguity checks.

Import binding shares wildcard targets and successful wildcard lookups for
the duration of `Binder::BindImports`. The key is the target program and
the requested export name. A path through an alias can depend on an import
that is still being bound. Such paths, misses and cycle detection stay local
to the lookup. Every importer checks its own local name and reports errors
at its own source location. A producer checks all its re-exports. A client
resolves a compiled interface's dependencies when it needs their names.

A namespace re-export such as `export * as ns from "./source"` also
leaves the forwarding module's scope alone. Its specifier owns the namespace
binding used for export lookup. Code in that module can use `ns` if it
imports or declares the name separately. A same-named local has no effect
on what a consumer imports. See [question 87](../../OPEN_LANGUAGE_QUESTIONS.md#87-should-a-namespace-re-export-introduce-a-local-name).

### 6.6. The `type` modifier

```ets
import { type Point, draw } from graphics.geometry
export { type Point as Vertex, draw }
export type { Color } from graphics.paint
```

The first two directives mark only `Point`. The last marks the whole
list. In `{ type as T }`, the requested name is `type`. In
`{ type type as T }`, the first word is the modifier. Repeating a
modifier on both the clause and one of its specifiers is an error.

The parser keeps the modifier on the syntax that owns it. When a
declaration file retains an import, the printer preserves the modifier
on each surviving binding. For example, printing
`import { type default as D, make }` as `import type D, { make }`
would also mark `make`.

The compiler accepts construction and static access through imported
classes. An annotation requires a regular import. The rule applies
equally to `import type { Marker }` and `import { type Marker }`.

The binder checks each [type export](../../runtime/plugins/ets/doc/spec/13_modules.rst#export-type-directive)
against its original declaration. Classes, interfaces, enums and type
aliases qualify. A variable of class type is still a value. A module,
namespace or annotation cannot be exported as a type. The same rules
apply to renamed bindings, default exports and re-exports.

```ets
class Box {}
const item: Box = new Box()
export { type Box, item } // OK
export type { item as Other } // Error ESE1024134
```

The compiler also accepts `export type class C {}` and the corresponding
interface and enum forms as ordinary exported declarations. These are
extensions to the top-level declaration grammar. A wildcard has no
selected name, so `export type *` is a syntax error. A lone `export type;`
exports a binding named `type`.
