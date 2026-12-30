# ArkTS compiler diagnostics

Each diagnostic has a category, a numeric ID and a message template. A
location identifies the source operation. The category and ID identify the
rule, even when two rules produce identical text.

| Prefix | Owner |
|---|---|
| `ESY` | Parser and syntax lowerings, before scope initialization |
| `ESE` | Binding, type checking and consistency with imported declarations |
| `W` | Compiler warnings, including semantic lint |
| `EP` | Plugin failures and plugin checks on source or runtime signatures |
| `EAC` | ArkTS project configuration |
| `F` | Driver, invocation, output and internal compiler failures |

An expression with invalid source has the checker's error type. A missing
expression type, an unknown compiler intrinsic or a failed phase contract
means the compiler broke an invariant. Report the operation and its source
position when available. Discarding an overload attempt must preserve the
failure, even when it points inside the argument list.

For example, `ESE0361` means the provider has no export with the requested
name. `ESE0362` means different declarations claim the same public name.
`W0073` means another spelling resolves to the same declaration under the
same name. A default and a named export have different public names.

A normal overload collision after erasure is `ESE0131`. When a plugin supplies
implicit arguments, the complete runtime signature can collide even though
the source signatures are distinct. That case is `EP0001`. `EP0002` reports a
plugin failure without an earlier error. `EP0003` carries a plugin's rejection
of a source function or call, at that function or call.

## Names and wording

Name the C++ constant after the rule it reports. Reuse it when the same
rule is checked in another phase. Keep the numeric ID and warning suppression
name stable when editing the text. Retire a redundant ID in the graveyard.

Write a complete sentence in ArkTS terms. Quote names, types and tokens.
Identify the operation that failed and, when known, give the actual and
expected types. Use one-based argument numbers and zero-based array indices.
Report an inaccessible member without revealing private declarations.
Suggest a change only if it is legal in the reported context.

Test the rendered message at its source position. Check that recovery
does not report the same mistake again or hide an independent error.

## Source locations

The CLI prints a basename when it identifies a single file in the report.
When two files share that name, it prints both paths. Use
`--ets-warnings:base-path=DIR` to show paths relative to a project directory.
The build-system format keeps the original file paths.

The parser accepts source fragments for declaration printing and tests.
Lowerings build index methods and default-export bindings directly.
There is no placeholder syntax in ArkTS. A run of adjacent `@` signs is
an unexpected token, including inside a type or parameter list.

## Semantic lint

Semantic lints run by default, including when building the standard library.
Use `--ets-semantic-lint=false` to disable these suggestions. Every lint has a
stable name for `@SuppressWarnings` in addition to its numeric diagnostic ID.

- `late-initialization` flags a property declared with `!`.
- `optional-interface-property` flags a written `?` on an interface property.
  Its default getter returns `undefined`. Its default setter, when present,
  throws `InvalidStoreAccessError`.
- `union-call` and `union-property` flag method calls and property accesses
  that dispatch over a union receiver. Narrowing to one receiver avoids both.
- `typeof-comparison` suggests `instanceof` for `==` or `===` between `typeof`
  and a written string literal, in either order, when the tag identifies a
  primitive type. Constant comparisons are reported by `constant-condition`.
  The `"object"` tag also matches `null`.
- `mixed-numeric-comparison` flags comparisons of `int` with `float`, or
  `long` with `float` or `double`, where the floating-point type cannot
  represent every integer of the other type. Integer literals that are exactly
  representable in the comparison's floating-point type are not flagged.
  Existing errors still apply.
- `numeric-precision` flags implicit conversions with the same risk in
  arithmetic, arguments, initializers, assignments and returns.
- `narrowing-assignment` flags a compound assignment that converts its
  result back to a narrower numeric type.
- `floating-point-bitwise` flags conversion of floating-point operands for
  bitwise and shift operators.
- `implicit-truthiness` flags non-Boolean conditions unless the checker can
  prove that the only falsy value is `undefined`.

`constant-condition` reports equality and `instanceof` tests whose result follows
from the operand types at that point in the program, or from constant folding.
`impossible-cast` reports an `as` check that cannot succeed for the source type.
`redundant-cast` reports an `as` cast when the independently typed operand and
the target have identical types. Literal casts and casts that can supply typing
context to their operand retain their existing diagnostics. An erased target can
still produce `unchecked-cast` when the runtime check cannot establish the
requested type.

## Adding or retiring a diagnostic

Keep each category in its own YAML file. Put a new entry before the
`graveyard` and run `frontend/scripts/normalize_yaml` on that file. The
script uses NumPy and ruamel.yaml. It assigns missing IDs and sorts entries.
Keep published IDs stable. When removing a diagnostic, move its ID into
the sorted `graveyard` of the same category.

The build runs `diagnostic.rb` and generates `diagnostic.h`. The entry name
becomes a C++ constant. Pass its parameters to `LogDiagnostic` in the order
of the `{}` placeholders. Text supplied as an argument is never interpreted
as part of the template. Use a distinct suppression name for each `LINT_`
warning.

Keep syntax checks over the written tree. If a rule needs a binding, type
or selected overload, report it once that information is available. If an
operation already failed, avoid follow-on errors that depend on its recovery
type. Continue checking independent operations. Cover both the failure and
a nearby valid case. CLI tests can check the exact sequence of IDs as well
as the exit status and the absence of partial outputs.

A position and an ID do not identify a unique failure. A literal may lack
several required fields, and two base interfaces can impose different
requirements at the same declaration. Keep each independent error. When
one source property generates two accessors, report a local name conflict
once on the second written declaration. Check the full diagnostic list in
`frontend/test/options/diagnostics.py` so a second report with another ID
or position cannot slip through.

## Optional lint warnings

`--ets-warnings` enables suggestions for final classes and methods and
unused type alias parameters. Select one with `--ets-warnings:enable=ets-suggest-final`
or `--ets-warnings:enable=ets-annotation-unused-generic-alias-warn`.
Both follow `--ets-semantic-lint=false`.

The compiler no longer suggests swapping operands, removing async functions
or lambdas, or prohibiting top-level statements. The old implicit boxing
option had no producer. Remove these options from compiler invocations.
Replace `ETSNOLINT` comments with individual line suppressions.

## Suppressing a warning on one source line

Use a single-line comment immediately before the physical line containing the warning:

```ets
// @SuppressWarnings("unchecked-cast")
return value as T;
```

The directive takes stable names from `suppression_name` in `warning.yaml` or
numeric warning identifiers such as `W369037`. Separate multiple quoted values
with commas. The directive filters warnings whose primary position is on the
next physical line. A trailing comment also applies to the next line. Each
unused name or ID produces a warning at the directive, including unknown names
and IDs. The compiler checks for unused directives after successful checking
and lowering.

The catalog fixes each diagnostic's category. The compiler checks the same
rules in every source directory. Suppression applies only to warning IDs.
Redeclaring a public instance field in a subclass is an error. A protected
field override must match the inherited type after generic substitution,
even if an initialization warning was suppressed. An inferred
long enum literal needs no warning. The unsupported `const enum` modifier
is a syntax error.

Use `--warnings-as-errors=true` to fail compilation if any warning remains
after source suppressions. Both standard library build targets use this flag.

The lexer recognizes the complete directive in single-line comments. Source
replacement clears the lexical metadata. Parsed fragments do not
contribute directives to their owning source. Keep directives for generated
stdlib sources in their templates.
