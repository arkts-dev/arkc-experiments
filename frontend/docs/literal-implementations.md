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

## Literal classes

```ets
literal class Label {
    readonly text: string
    readonly tooltip?: string
    width?: int
    visible: boolean = true
}

literal class Title extends Label {
    readonly level: int
}

let heading: Title = { level: 2, width: 120, text: "Results" }
```

`Title` has ordinary class identity and storage. Both `level` and `text`
must be supplied. `new Title()` is unavailable, including through default
construction by reflection. The word `literal` remains an identifier
outside the class modifier position.

This is an experimental extension to the [class](../../runtime/plugins/ets/doc/spec/9_classes.rst)
and [object literal](../../runtime/plugins/ets/doc/spec/7_expressions.rst)
rules. Ordinary concrete class literals still call a zero-argument
constructor and then evaluate and assign properties in order. A literal
class guarantees that instance initialization cannot call a user
constructor, invoke a setter or publish an incomplete receiver.

| Public instance field | Construction |
|---|---|
| `x: T` or `readonly x: T` | Required, even for primitives and `T = U \| undefined` |
| `x?: T` | Omission supplies `undefined` |
| `readonly x?: T` | Constructor input, omitted value is `undefined` |
| `x: T = constant` | Caller may supply a replacement |
| `readonly x: T = constant` | Fixed by the class |

An explicit default also takes precedence on an optional field.

A literal class can implement interfaces and have methods and static
state. It must be concrete, must have no enclosing receiver and can extend
only `Object` or another literal class. An ordinary base initializer can
dispatch to an override before the derived fields exist. Restricting
the entire chain prevents that case. Instance fields must be public.
Explicit constructors, late fields, field redeclarations and executable
instance defaults are rejected. Only storage fields are inputs.

The caller evaluates and converts each input exactly once, left to right.
A throw stops the sequence. A real constructor forwards the inherited
inputs to its base before initializing its own fields. The caller then
stores the supplied mutable options. Omitting an option costs no argument
slot unless it is readonly. With zero required fields the class exposes
ordinary empty construction, also usable by an ordinary subclass.
An ordinary subclass keeps ordinary initialization rules.

[Runtime tests](../test/runtime/ets/literal_class.ets) cover side effects,
throwing inputs, generic bases, interface dispatch and reflection.

### Separate compilation

`literal class` in a declaration explicitly promises field construction.
A declaration writes `visible: boolean = ...` to publish a default without
publishing its value. This applies to plain and embedded declarations
and the declaration index. Omitting a constructor in an ordinary
declaration still grants no construction access.

The constructor takes mandatory fields and uninitialized readonly fields.
The base slots form a prefix. Each class sorts its own slots by decoded
field name. When all slots are optional readonly inputs, the compiler
also emits an empty constructor. Positional calls to the field entry are
unavailable in ArkTS. The entry is visible to the VM as a real `<ctor>`.

Reordering fields or adding mutable options preserves the calling
convention. Changing slot names, roles, types or the base chain requires
rebuilding clients. Adding an optional readonly field also changes the
constructor. Mixed builds compare the two APIs. The VM cannot detect a
change that gives the same parameter types different meanings. Swapping
in such a library can silently misbind an old client's arguments.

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
hierarchy consists of 57 literal classes across 41 files. Callers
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

* **Required fields.** Fourteen fields previously used `!:`. They now
  have ordinary types and must be supplied at construction, including
  through inheritance and separate compilation. Both `new LazyScrollableListStyle()`
  and an empty literal lack `lazy`. Five required booleans in `MenuStyle`
  and `TextCursorStyle` now have primitive storage. A missing value is a
  compile-time error.
* **Identity.** All clients constructing a given style get the same
  declared runtime class. The interface-literal reflection flag is false.
  A two-module interpreter test verified identity, inherited writes,
  optional fields and independent instances.
* **Compatibility.** Rebuild the framework and clients together.
  A client compiled against the interface expects a width getter.
  A client compiled against the class expects a field. Both mismatched
  combinations failed to link. External code implementing a style
  interface must also migrate. The SDK had no such implementations.
  Clients of the intermediate class version may expect an empty
  constructor that no longer exists.

## Preso and other ArkUI3 data classes

`PresentationOptions`, `SlideData`, `PresoFooter`, `LayoutNode`,
`TextGridCell` and `DeckConfig` now use the same construction rules.
Call sites keep their object literals. Independent interfaces such as
`ButtonOptions` and `ImageOptions` remain available to other implementers.

A [Preso archive](../../runtime/tests/arkui3/source/arktsx/preso/lib/preso.ets)
contains compiled deck code. Contract **2** requires a deck rebuilt with
the matching compiler and SDK. The player rejects older or missing
contracts. The archive format remains **1**. External packers, including
`preso-web`, must rebuild the code before writing the new contract number.
Changing a manifest alone leaves old accessor calls in the ABC.

## Release measurements

### Moving implementation classes to consumers

These measurements cover the change from `21f452ceb` to `a85643868`,
before the introduction of literal classes.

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
from the per-module version. The remaining 529 generated implementations
contain 8,425 methods. Across all classes the method count went from
44,152 at `21f452ceb` to 38,655.

**Producer experiment.** A temporary compiler selected either the three
most frequent styles or all 56 by exact name. Keeping their implementations
in the producer shares one implementation per interface across clients,
but each derived implementation still repeats base fields and accessors.
All declaration indexes stayed identical to the original. The experiment
only measured placement. A real opt-in would need a public construction
contract in every declaration format and a stable way to initialize readonly
properties. A literal class declares the storage directly.

### Requiring complete construction

Eight alternating pairs after warm-up compare `a85643868` with the
compiler and SDK using literal classes. Each process compiles one target
at Release O1 with prebuilt dependencies. Time and RSS are medians in
ms and MiB.

| Workload | `a85643868` | Literal classes | ABC bytes |
|---|---:|---:|---:|
| Preso demo | 638.5 / 122.9 | 569.8 / 115.2 | 730,532 → 682,376 |
| Chat library | 571.0 / 110.3 | 572.3 / 111.0 | 422,712 → 426,792 |
| Preso library | 781.6 / 129.3 | 765.2 / 128.6 | 626,900 → 620,076 |
| UI framework | 2,711.0 / 255.1 | 2,731.6 / 256.5 | 1,680,880 → 1,686,812 |

Preso compiled 1.12× faster, winning all eight pairs. The other three
timing ranges overlapped. Chat retained the same 839 records and 2,857
methods. Saving converted inputs before construction added 1,291
`sta.obj`, 421 `lda.obj` and 61 `mov.obj` instructions. Another 1,260
field stores now use a register instead of the accumulator.

Total ABC size fell from 5,400,896 to 5,361,716 bytes. The number of
method bodies fell from 38,655 to 36,910.

Across the same 14 targets, the compiler now generates 475 implementations
for field-only literals and three for literals with methods. They contain
6,848 methods. In the Preso demo, the number of implementations fell
from 72 to 26 and their method count from 1,582 to 218.

`ComponentInfo` (1,566 methods) and `ApplicationOptions` (612) remain the
largest sources of generated methods across the 14 targets. Making
either a class would also remove the option of independently
implementing its interface.
