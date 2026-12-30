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
Generated code refers to selected runtime declarations through internal aliases.

## 4. How variables are stored

All declared variables in source files are inserted into scopes - during parsing the source code. Each scope (local scope, param scope, global scope, ...) has a **bindings_** named field, that stores the identifier, and a pointer to the created Variable objects.

 * map<string, Variable*> bindings_

Each scope has a pointer to its parent scope. When a variable is referred in source code, the actual scope is checked. If the variable is not found in the actual scope, its parent scope is investigated, and so on. Search continues until the global scope is reached, which is the end of scope chain.

### 4.1. Storage of imported variables

Both import and export directives are only allowed in top-level. It means, that all the export marked variables are placed into the global scope of the actual program. Similarly, all the variables are stored in the global scope of the actual program that are imported.

According to this, global scope has an extra **foreignBindings_** member that helps to know which variables are defined locally and imported from external sources.

  * map<string, Variable*> bindings_
  * map<string, boolean> foreignBindings_

So, all the variables in global scope are inserted into **bindings_**, and also placed into the **foreignBindings_** as well.

### 4.2. How to import variables

When importing variables from an external source, only the global scope of the external source is checked for the variables. Only those variables can be imported, that are not foreign (name of the variable is in `foreignBindings_` with `false` value) and marked for export.
This **foreignBinding_** member helps to eliminate "export waterfall" that is demonstrated by the following example:


```
// C.ets
export let a = 2
```

```b.ets
// B.ets
import { a } from c.ets  // 'a' marked as foreign
```

```
// A.ets
import { a } from b.ets
// 'a' is not visible here, since 'a' is foreign in B.ets
```

### 4.3. Improvement possibilities/suggestions

Foreign marker can be improved. Since **Variable** objects are stored by pointers, it is not a solution to remove 'export' flag when they are imported. Deep copy of **Variable** objects is a solution, to remove 'export' flag when variables are imported, but it could significantly increase memory consumption.

Currently, all variables - locally defined or imported ones - are stored in `foreignBindings_`. It could be enough if just imported ones are placed into that structure.


## 5. Import directives

Import directives make entities exported from other compilation units available for use in the current compilation unit by using different binding forms.

An import declaration has the following two parts:
* Import path that determines a compilation unit to import from;
* Import binding that defines what entities, and in what form—qualified or unqualified—can be used by the current compilation unit.

Import directive use the following form:
```'import' allBinding|selectiveBindings|defaultBinding|typeBinding 'from' importPath;```

## 5.1. Resolving importPath

The import path can be a declared module name, a dependency alias or a path.
The resolver maps a module name and the path of its root to the same program.

## 5.2. Handle binding forms (allBinding|selectiveBindings|defaultBinding|typeBinding)

The import specifier list will be filled until an import directive can be found, which may contain the following binding forms:

### 5.2.1. allBinding: '*' importAlias

```import * as N from "./test"```

 It is mandatory to add importAlias, but there is a temporary exception due to stdlib sources, which will have to be handled later and eliminate from the current implementation.
The name of a compilation unit will be introduced as a result of import * as N where N is an identifier. In this case, it will be parsed by the *ParseNameSpaceSpecifier* (outdated/deprecated name, left from an old version of the standard). The allocated ImportNamespaceSpecifier AST node will be created here with the imported token, and that will be added to the specifier list.

### 5.2.2. selectiveBindings: '{' importBinding (',' importBinding)* '}'

The same bound entities can use several import bindings. The same bound entities can use one import directive, or several import directives with the same import path.
```import {sin as Sine, PI} from "..."```

The *ParseNamedSpecifiers* method will create the *ImportSpecifier* AST Node with local name, which in case of import alias it will be a different identifier than the imported token. This specifier will be added to the specifier list.

### 5.2.3 defaultBinding: Identifier | ( '{' 'default' 'as' Identifier '}' );

Default import binding allows importing a declaration exported from some module as default export. Knowing the actual name of the declaration is not required as the new name is given at importing. A compile-time error occurs if another form of import is used to import an entity initially exported as default. As for now the compiler only support the following default import syntax:
```import ident from "...""```
but not the
```import { default as ident} from "..." "```
The latest one recently added to the standard (#17739)

The *ParseImportDefaultSpecifier* will create an *ImportDefaultSpecifier* AST node with the imported identifier member, and it will be added to the specifiers list.

### 5.2.4. typeBinding: 'type' selectiveBindings;

```import type {A} from "..."```

The difference between import and import type is that the first form imports all top-level declarations which were exported, and the second imports only exported types. There are two possible import kind that can be set to the *ResolvedImportDeclaration* AST node:
* ir::ImportKinds::ALL;
* ir::ImportKinds::TYPES

The *ParseImportDeclarations* method itself will set the importKind member if it will met a type keyword token during the parsing process of import directive.

## 5.3. Build ResolvedImportDeclaration nodes

The *ResolvedImportDeclaration* nodes will be added to the statements list.

The binder component will build/validate all the scope bindings. It's not a standalone analysis; each binder validation is triggered during the parsing process. Currently, the triggers can include:
* Create a new scope
* Add a declaration for the current scope. If the current scope cannot accept the binding due to the scoping rules, a SyntaxError `es2panda::Error` is raised.

So the binder's BuildImportDeclaration method will be called for every *ResolvedImportDeclaration* nodes which will import these foreign bindings specified in the specifiers and insert it to the global scope's variable map, called *bindings_*.

## 6. Exported declarations and export directives

Top-level declarations can use export modifiers that make the declarations accessible in other compilation units by using import.
The declarations not marked as exported can be used only inside the compilation unit they are declared in.

In addition, only one top-level declaration can be exported by using the default export scheme. It allows specifying no declared name when importing.
A compile-time error occurs if more than one top-level declaration is marked as default.

The export directive allows the following:
* Specifying a selective list of exported declarations with optional renaming; or
* Specifying a name of one declaration; or
* Re-exporting declarations from other compilation units; or
* Export type

One important difference that stands out looking the parser sections  is that unlike import declarations, export declarations are not included in the dumped AST as a separate node, except for reexport declarations. This is a shortcoming that would be useful to address, but requires a major overhaul, which could be part of the rearchitecting phase.

There are compile time checks for the following:
* Exporting one program element more than once (like, exported as a type and also as a default export)
* Clashing names, because two program elements cannot be exported on the same name (could occur when aliasing)
* Trying to type export something, which is not a type

In case of handling some variants of the export (like selective and default export) the compiler extensively use an object called Varbinder
* It is a persistent object during the entire process of parsing, the lowering phases and checking
* The binder is shared among all parsed program files, making it suitable for checks, such as those used in default exports.

### 6.1. Exported declarations

Top-level declarations that can use export modifiers

```
export class TestClass {}

export function foo(): void {}

export let msg = "hello"
```

In nutshell, when a top-level declaration is exported, the following happens:
* The definition is stored in the global scope of the given file
* It gets a specific *ModifierFlag* after the export is parsed, the flag depends on the type of the export
* After this, it can be imported by another file using the specific import syntax
* The file doing the import stores its own definitions and the ones it imports, separately

### 6.2. Default export

Default import binding allows importing a declaration exported from some module as default export

```
//export.ets
export default class TestClass {}

//import.ets
import ImportedClass from "./export"
```

The basic rules of a default export and import are the following:
* Only one default export can exist per module, because it has a dedicated syntax
* When importing a default exported program element, any name can be used, as long as it does not clash with other names
* The original name of the default export can also be used when importing, but it is not necessary:

A brief description of what happens when the compiler is running:
* The *default* modifier itself is parsed in the *Parser::ParseMemberModifiers* method
* The exported declaration itself is parsed in the *Parser::ParseTopLevelDeclStatement* method
* It gets the *ModifierFlags::DEFAULT_EXPORT* flag
* As mentioned, only one default export is allowed per module and since every parsed program uses the same binder it is stored there as a member
* This member of the binder is set in the *ScopesInitPhase::ParseGlobalClass* method, where an error is thrown if more than one default export exists

### 6.3. Single export

Single export directive allows to specify the declaration which will be exported from the current compilation unit using its name.
```
export v
let v = 1
```

### 6.4. Selective export

Each top-level declaration can be marked as exported by explicitly listing the names of exported declarations. An export list directive uses the same syntax as an import directive with selective bindings:

```
function foo(): void {}

export {foo}
```

Renaming is optional:

```
function foo(): void {}

export {foo as test_func}
```

The selective export directive is parsed in the *Parser::ParseExport* method, it will calls the *Parser::ParseNamedSpecifiers* method to parse the export specifiers, which are the selective bindings after the *export* keyword:
```
export {a, b, c}
```

At this point these are only identifiers stored in an *ir::Identifier* node for each name.

Most part of the selective exports are handled in the lowering phase of top level statements via the  *ImportExportDecls* AST visitor

A brief description of how it works currently:
* In the first step a map named *fieldMap_* is populated with every definion in the parsed file while via visitor methods, like *ImportExportDecls::VisitFunctionDeclaration* and *ImportExportDecls::VisitVariableDeclaration*
* Another visitor method called *ImportExportDecls::VisitExportNamedDeclaration* stores the selective exported names in another map called *exportNameMap_*
* The logic is handled in the *ImportExportDecls::HandleGlobalStmts*, which contains checks and throws errors, if necessary

    * This method loops through the *exportnameMap_* map and searches for the given names in the *fieldMap_*

        * If something is found, it gets the *ModifierFlags::EXPORT* flag (it only handles the original names and ignores aliases)
        * Currently, this solution does not support aliasing and only works with function and variable declarations

As it has been mentioned above, renaming inside selective export is still under development. Its process is currently as follows, and this is what is expected:
* The logic itself is still handled in the same AST visitor, called *ImportExportDecls*
* A multimap is introduced to handle aliasing, which is stored in the binder for every parsed file
* It is populated in the *ImportExportDecls::VisitExportNamedDeclaration* method next to the other map named *exportNameMap_*

* As for the functionalities:

    * It will support renaming, as expected
    * It will checks for clashing names, when the given alias is a name, which is also exported, like:

        ```
        export function foo(): void {}
        let tmp_var = "hello"
        export {tmp_var as foo}
        ```

    * It also checks for clashing names between the different types of exports, like export type, default export and export declaration.
    * A compile time error will be thrown, if something is being imported using its original name, but it was exported with an alias
    * Similar behaviour will occur if something is being referred by its original name after being imported with a namespace import:
        ```
        //export.ets
        function test_func(): void {}

        export {test_func as foo}

        //import.ets
        import * as all from "./export
        all.test_func() //A compile time error will be thrown at this point, since 'test_func' has an alias 'foo'
        ```
    * Support for exporting an imported program element will also be added at some point:
        ```
        //export.ets
        export function foo(): void {}
        //export_imported.ets
        import {foo} from "./export"

        export {foo}
        ```
     * This would also support aliasing:
        ```
        import {foo} from "./export"

        export {foo as bar}
        ```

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

`ReExportDeclaration` owns its `ResolvedImportDeclaration`, which owns the
specifiers. A structural walk visits each of these nodes. The binder handles
the enclosing export and skips ordinary import binding for its child.
`ValidateReexports` resolves the selected names and checks for ambiguity.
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
