# Object literal implementations

## Ownership and binary compatibility

The [lowering](../compiler/lowering/ets/interfaceObjectLiteralLowering.cpp)
uses the pair **(constructing module, target declaration)** as the key for
a field-only interface or abstract class literal. The first use creates a
class. The module's other uses share it, including uses in parts and
closures. A generic declaration has one implementation with its own type
parameters. The checker substitutes the original bounds into those
parameters. Client imports cannot change their meaning.

The implementation class belongs to the client even when several modules
share an ABC. Reflection can distinguish two clients' classes. An interface
literal retains the standard `InterfaceObjectLiteral` annotation. A literal
that supplies methods needs its own implementation and capture layout.
An ordinary concrete class literal uses the class itself.

Previously the producer generated a public constructor for eligible
exported types. For `interface Pair { readonly left: int; readonly right: int }`,
both field orders gave the constructor the same two integer parameters.
Replacing the library with its fields reversed silently changed an old
client's result from `11 22` to `22 11`. Now the caller and constructor
agree on the slots within a single compilation. The client continues to
use the interface's named accessors. [Separate compilation tests](../test/options/modules.py)
replace the library under the same client built from plain declarations,
embedded declarations and a declaration index.

**Migration.** Rebuild clients that refer to the former producer's
`$ObjectLiteral` classes before deploying a library that omits them.
These names are visible in ABCs and through reflection but do not
appear in the generated declaration API. With the interface API unchanged,
a new client ran against the old ArkUI3 library. The reverse failed
because the old client referenced the removed `TextStyle$ObjectLiteral`.

The old export scan could even reject an unused abstract class with a
private constructor. The synthetic subclass could not call `super()`.
Now exporting that class succeeds. A client attempting a literal gets
the diagnostic for a missing accessible zero-argument constructor.

## What else a declaration emits

The audit of class construction, record registration and the
[ABC emitter](../compiler/core/emitterRecords.cpp) found no other pass
that creates an implementation class solely because an eligible type
is exported. A fixture with unused interfaces, inheritance, a generic,
a default method, an abstract class, an enum, a namespace and a
user-defined `Partial<T>` lost seven extra
classes and 16 method bodies. Its ABC shrank from 5,216 to 4,028 bytes.
Its 1,096-byte declaration index was identical.

* The compiler has no remaining built-in `Partial<T>` class generator.
  [Decision 31](../../OPEN_LANGUAGE_QUESTIONS.md#31-should-arkts-provide-partial-required-and-readonly-utility-types)
  also covers `Readonly` and `Required`.
* Modules and namespaces have records and can have empty static
  initializers. An enum has its own class, item table, lookup and
  enumeration methods. An ordinary source class can receive an implicit
  constructor. An annotation declaration has a record for its fields
  and defaults. Each record describes the declared runtime entity.
* Interface properties have getter and, when writable, setter signatures.
  Optional ones also have default bodies. On a class that omits the
  property, the getter returns `undefined` and the setter throws the
  standard `InvalidStoreAccessError`. A literal needs real storage even
  for an omitted writable property. Code can assign to it later.
* Classes implementing properties receive dispatch accessors. A method
  can require a bridge for an inherited runtime signature. Neither case
  requires a second class. Array and union descriptors, `Any` and
  `undefined` use external runtime records when referenced.
* Closures and method references can generate classes for expressions.
  A function type alone does not generate an implementation class.

## ArkUI3 styles

The [Style](../../runtime/tests/arkui3/source/arktsx/framework/lib/components/style.ets)
hierarchy now consists of 57 concrete classes across 41 files. Callers
still write `let style: TextStyle = { fontSize: 24 }`. A `TextStyle`
instance inherits 82 writable fields from `Style` and adds 24. Derived
styles reuse the inherited storage. Literal lowering has no special
case for ArkUI3.

The 15 styles with multiple parents extend their style base and implement
the other interfaces. For example, [TextFieldStyle](../../runtime/tests/arkui3/source/arktsx/framework/lib/components/textFieldStyle.ets)
extends `TextStyle` and implements `TextFieldOptions` and `PlaceholderOptions`.
It provides real fields for the options, including the ones omitted in
a literal. A [regression test](../../runtime/tests/arkui3/source/arktsx/framework/packages/test/lib/style.test.ets)
writes through both the base class and an options interface.

* **Required fields.** Fourteen fields use `!:`. A literal must supply
  them, even through inheritance and separate compilation. For example,
  `let list: LazyScrollableListStyle = {}` is missing `lazy`.
  Explicit `new` can construct an instance before those fields are set.
  Reading one too early throws `NullPointerError`. Five booleans in `MenuStyle`
  and `TextCursorStyle` use boxed storage to represent this state.
  Their options accessors still return primitive booleans. A plain
  `boolean` field would allow omission and default to `false`.
* **Identity.** All clients constructing a given style now get the same
  declared runtime class. The interface-literal reflection flag is false.
  A two-module interpreter test verified identity, inherited writes,
  optional fields and independent instances.
* **Compatibility.** Rebuild the framework and clients together.
  A client compiled against the interface expects a width getter.
  A client compiled against the class expects a field. Both mismatched
  combinations failed to link. External code implementing a style
  interface must also migrate. The SDK had no such implementations.
  The UI, A2UI and Media declaration indexes changed in the measured
  set. Eleven others were byte-identical. WebView also changes its
  style API outside this set.

## Release measurements

Linux x64, Release, BCO O1, `--thread=0 --simultaneous`, memo plugin,
source packages with ABC dependencies and declaration indexes. Each
variant rebuilt the UI framework and affected dependencies. The Preso
demo has 15 source files. Chat is the 20-file library. Times are medians
of rotated runs after warmup. All 14 ABCs and their indexes reproduced
byte for byte within each variant after a clean SDK build. The last two
variants are experiments outside the repository.

Cells show wall time in ms / peak RSS in MiB. The framework had five
runs per variant, Preso and Chat ten each.

| Policy | UI framework | Preso demo | Chat library | Total ABC bytes |
| --- | ---: | ---: | ---: | ---: |
| Exported types at `21f452ceb` | 3,142 / 302.0 | 571 / 118.6 | 576 / 116.1 | 5,599,756 |
| Per module, original interfaces | 4,065 / 411.1 | 942 / 163.7 | 929 / 157.2 | 9,305,380 |
| **Per module, concrete styles** | 2,698 / 255.2 | 629 / 122.9 | 565 / 110.3 | 5,400,896 |
| Producer for 3 style interfaces | 3,225 / 312.6 | 717 / 134.1 | 760 / 136.8 | 6,820,340 |
| Producer for 56 style interfaces | 3,173 / 307.8 | 637 / 127.1 | 582 / 116.6 | 5,827,388 |

The 14 ABCs cover the UI framework, video, video-codec-gav1, A2UI,
aesthetics, AI components, diagram, Preso library, scene, A2UI billboard,
gaze, media, Preso demo and Chat. The total counts each compiler output
once. It excludes other libraries in a deployment.

Compared with `21f452ceb`, the framework compiled 1.16× faster and
Preso took 1.10× as long. Their timing ranges did not overlap across
the two revisions. Chat was close to flat, with overlapping ranges
of 570–585 ms and 562–571 ms.

**Why styles matter.** Keeping the original interfaces while moving
generation to the consuming module produced 106,746 literal methods,
including 105,674 accessors. Each of 159 modules constructing `Style`
needed 164 accessors and a constructor. `TextStyle` added 19,809 methods
in 93 modules and `OrientedFlowStyle` added 18,462 in 102 modules.
Together the three types accounted for 64,506 methods.

The measured targets include 56 styles. Only 40 were constructed.
Making them concrete removed 533 generated classes and 98,321 methods
from the per-module version. The remaining 529 literal classes contain
8,425 methods. Across all classes the method count went from 44,152 at
`21f452ceb` to 38,655.

**Producer experiment.** A temporary compiler selected either the three
most frequent styles or all 56 by exact name. Keeping their implementations
in the producer shares one implementation per interface across clients,
but each derived implementation still repeats base fields and accessors.
All declaration indexes stayed identical to the original. The experiment
only measured placement. A real opt-in would need a public construction
contract in every declaration format and a stable way to initialize readonly
properties. The compiler has no such opt-in.

## Remaining costs

Preso previously called constructors supplied by its dependencies. Its
own ABC now contains 72 generated classes with 1,582 methods. Three types
account for 1,125 of them, including 612 for `PresentationOptions`, 405
for `SlideData` and 108 for `PresoFooter`. The demo grew from 660,900 to
730,532 bytes. Chat has nine such classes with 176 methods and grew from
418,144 to 422,712 bytes. The UI framework fell from 1,989,560 to
1,680,880 bytes.

Across all 14 ABCs the largest contributors are `ComponentInfo` (1,566 methods),
`PresentationOptions` (816) and `ApplicationOptions` (612). In a temporary
copy, converting these three interfaces as well reduced the 14 ABCs
from 5,400,896 to 5,267,076 bytes. Preso went from 730,532 to 704,544
bytes and Chat from 422,712 to 419,760. This was a size experiment only.
Each change would break another public interface. None shares fields
with `Style`.

A separate question is whether ArkTS should allow a class to require
initialization by a literal while disallowing an empty `new`. That would
avoid exposing incomplete objects and could remove the boxed storage
for required primitives.
