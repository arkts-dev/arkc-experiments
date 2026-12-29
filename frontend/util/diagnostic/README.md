# Diagnostic YAMLs
The YAML files in this directory (and scattered in a few others) encode the various diagnostic messages that es2panda might emit.

Are you about to contribue a [new diagnostic](#adding-new-diagnostics), or [delete](#deleting-already-committed-diagnostics) or [modify](#modifying-an-existing-diagnostic) an existing one?  Jump to the ["Contributing" section](#contributing)!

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

## Validation
YAMLs are validated at build time in `ets_frontend/ets2panda/util/diagnostic/diagnostic.rb`. 

Additional linting is done by running `ets_frontend/ets2panda/scripts/lint_yaml` manually or by running it on the CI.

## Normalizing
After any YAML modification, run either of these:
```bash
# to normalize all diagnostic YAMLs:
ets_frontend/ets2panda/scripts/normalize_yaml --all
```

```bash
# to only normalize a specific file:
ets_frontend/ets2panda/scripts/normalize_yaml /path/to/file.yaml
```

## Contributing
## Install Python dependencies
You might need to run `scripts/install-deps-ubuntu -i=test` if you haven't done so in a while.

Or you can run `pip install numpy ruamel.yaml`.

### Adding new diagnostics
Add them at the end, before the `graveyard` (if one exists).  Do not add an `id` field.  Then run `normalize_yaml`, as [described above](#normalizing).

```yaml
...
- name: YIELD_IN_GENERATOR_PARAM
  id: 54
  message: "Yield is not allowed in generator parameters."

- name: MY_NEW_DIAGNOSTIC
  message: Oops, something happened
  # *NO* `id` field!

graveyard:
- 317
# See ets_frontend/ets2panda/util/diagnostic/README.md before contributing.
```

### Deleting already committed diagnostics
Copy the `id` to the `graveyard`, then delete the diagnostic entry, then run [run `normalize_yaml`](#normalizing) to sort the `graveyard` entries.

See `semantic.yaml` for an example of how it should look.

```yaml
- name: YIELD_IN_GENERATOR_PARAM
  id: 54
  message: "Yield is not allowed in generator parameters."

# Removed diagnostic:
# - name: MY_NEW_DIAGNOSTIC
#   id: 12345
#   message: Oops, something happened

graveyard:
- ...
- 12345 # copied from the removed diagnostic
# See ets_frontend/ets2panda/util/diagnostic/README.md before contributing.
```

### Modifying an existing diagnostic
If you only modify the `message`, then no other action is needed.  If you rename it (modifying the `name` field), then you need to run `normalize_yaml` again.

Do not modify the `id`.  If you do, add the old value to the `graveyard`, same as if you were [deleting it](#deleting-already-committed-diagnostics).

## Format
### Console
Diagnostics emitted by frontend tools follow this format:

```
[file_name:line:column] Type PRE01234 Long description of error
```

Where `Type` is the type of diagnostic (eg.: semantic error, warning), `PRE` is a [kind prefix](#prefixes) and `01234` is a numeric identifier that is unique among diagnostics of a kind, but not necessarily between diagnostics of different kinds.

A concrete example:
```
[export_anonymous_with_object_expreesion.ets:16:16] Semantic error ESE0174: Cannot infer type for gensym%%_anonymous_const because class composite needs an explicit target type
```

### Prefixes
Frontend tools (like `es2panda`) prepend these prefixes to the numeric identifier of the diagnostic message:

- F: fatal
- ESY: syntax
- ESE: semantic
- W: warning
- WP: plugin warning
- EP: plugin error
- ED: declgen ets2ts error
- WD: declgen ets2ts warning
- EID: isolated declgen
- EAC: ArkTS config error
- S: suggestion

### YAML
The format in the YAML files is mostly self-explanatory, but see the [quickstart section below](#contributing) before making changes.

```yaml
- name: INVALID_TUESDAY_WIDGET
  id: 12345
  message: "Widget '{}' of type '{}' is only valid on Tuesdays"
```

The `id` is the unique identifier that the user will see, the `name` is the unique name for the generated C++ object.  The prefix is not included here.

The `message` is a string with any number of placeholders (`{}`) that are substituted at run time.  The apostrophe/single-quote is not part of the placeholder.


## Background
Adding new diagnostics at the end of diagnostic YAMLs used to result in lots of Git conflicts, because everyone was trying to modify the same part of the same file.

This first problem was mostly solved by sorting diagnostics by their name.

That still left the problem of unique but human-friendly identifiers, which was (mostly) solved by generating IDs randomly.  `normalize_yaml` has an explanation of the math behind this.

The deleted ids were also not tracked, so the graveyard was added.  It is also kept sorted to minimize conflicts and to make it easier to find ids.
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
A field override is always checked against the inherited type after generic
substitution, even if an initialization warning was suppressed. An inferred
long enum literal needs no warning. The unsupported `const enum` modifier
is a syntax error.

Use `--warnings-as-errors=true` to fail compilation if any warning remains
after source suppressions. Both standard library build targets use this flag.

The lexer recognizes the complete directive in single-line comments. Source
replacement clears the lexical metadata. Formatted AST fragments do not
contribute directives to their owning source. Keep directives for generated
stdlib sources in their templates.
