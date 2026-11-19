# Type judgments and erased dispatch

The frontend distinguishes source type judgments from the runtime representation used by dispatch. The following sections describe these operations and their current implementation limits.

## Source judgments

For valid semantic types under the same explicit assumptions:

- Identity means indistinguishable types. It includes generic arguments and qualifiers. It never means only the same generic declaration.
- Subtyping permits substitution without an implicit value conversion. Identity implies subtyping.
- Assignment compatibility accepts a subtype or a language-defined implicit conversion. Numeric widening, boxing/unboxing and enum value conversion are conversions, not generic variance rules. Subtyping implies assignment compatibility.
- Explicit assertions admit executable runtime carrier checks without predicting whether they can succeed. Unsupported value conversions remain rejected; contextual numeric literal typing precedes assertion admission. Nonliteral Int as Long is rejected.
- Equality has value/reference execution rules, without a comparability relation or an approximate overlap admission gate.

TypeRelation borrows const type operands and keeps proof/cache execution state private. Its judgments do not mutate operand types; construction still owns publication and invalidation, and a const pointer does not make an unfinished type a completed fact. Read-only boxing and array-element queries preserve pointer constness.

TypeRelation returns outcomes; assignment, invocation and cast callers own diagnostic reporting. Neither diagnostics nor checker status selects the meaning of a judgment. Completed relation answers and active proof state are private to TypeRelation and are discarded with that checking execution. Obsolete plugin enum names and numbers belong to the public API generator, not compiler declarations.

Assignment results report acceptance, rejection or ambiguity; callers install expression adjustments. Failed alternatives must not install adjustments. Error recovery acceptance is not evidence that an overload candidate is semantically valid. Contextual literal inference precedes these judgments and does not create new subtype rules. Reference unions preserve their existing representation for numeric wrapper conversions: alternative-specific numeric conversion would require runtime dispatch. Enum extraction retains its explicit conditional-branch conversion plans. Wildcard reads expose the upper bound, while parameters and write targets retain the unknown argument.

Signature parameter comparison, override compatibility, and call-domain coverage are distinct declaration operations. Omitting a return type from a declaration comparison must not change identity or subtyping inside nested types. Ordinary mutable tuples remain invariant in their elements. Recursive identity may close a cycle only with completed evidence: an alias under construction cannot discharge an enclosing obligation during union normalization.

Object-literal classes declare their implemented interface before ordinary scope, binding and type checking. That checking enforces every abstract overload; a method with a different parameter count does not implement an overload. There is no separate permissive pre-check that can overrule the generated class judgment. Partial projections use their generated nominal declaration and ordinary inheritance; supplied source arguments are applied through generic instantiation. Identity checks do not rewrite projection origins. After recheck, opaque utility annotations reconstruct their projection from the current source declaration instead of retaining a detached generated symbol. Accessor-backed storage is distinguished from a field implementation of an interface property. Its existing field name and metadata are retained for reflection and JSON; the accessor declarations undergo ordinary method checking.

## Ark runtime dispatch

The runtime authority is ETSProtoIsOverriddenBy in runtime/plugins/ets/runtime/ets_vtable_builder.cpp. At equal arity, primitive kinds must match; reference returns are covariant and reference parameters are contravariant. A derived never return is accepted specially. Reference compatibility uses erased class/interface inheritance, array components and runtime union constituents. JVM descriptor inequality is not an Ark bridge criterion.

Source checking records validated override relationships. Bridge lowering selects the recorded implementation and asks whether its emitted calling convention already overrides the base convention. Only a missing adaptation requires a bridge. Signature comparison accounts for primitive lowering from the original declarations: a type parameter retains its reference bound, while a concrete boxed primitive in a method header is unboxed. Substituting bounds first loses this distinction. A generic adapter retains its base declaration as AST provenance, and primitive lowering preserves the reference slots originating in type parameters. Source overload equality before lowering does not identify these distinct calling conventions; bridge selection checks runtime coverage instead. Recheck invalidates override records for edited programs and retains records for unchanged dependency ASTs; checking a method replaces its own previous records.

A source tuple [T] uses a specialized generic Tuple wrapper, but its assembly type is the erased wrapper class. Substituting T's bound throughout a signature creates [Bound], which is not a semantic supertype of [T]. Equal erased classes justify an adapter representation step only after a source override has been established; they never justify arbitrary source generic assignments.

Bridge selection consumes checked source overrides. Generated source adapters still undergo ordinary checking; they must not bypass it by patching semantic metadata. An eventual bound-call lower representation must validate its adaptations explicitly. Runtime compatibility is not inserted into source relation caches.

RuntimeType is a structured erasure projection. It reads nominal declaration identities and the array assembly element/rank. Utility projections keep their own emitted declaration; their source origin is neither their erased class nor the owner of their generic member parameters. Each union freezes its structured assembly constituents when its emitted name is published, so completing a recursive alias cannot retroactively change an emitted descriptor. It does not parse rendered assembler names or depend on pandasm. Collapsed unions retain their assembly constituent and its array rank; an empty constituent list is never a successful runtime proof. Recursive aliases use the same erasure fallback as emission. RuntimeTypeQuery owns assembler names, array dimensions and union assembly constituents; Type has no assembler formatting interface. Source type rendering belongs to TypePrinter.

## Assertions, type tests and flow facts

EffectiveTypeQuery computes a source effective type E(T) for the emitted carrier check, including undefined. It preserves T <: E(T), retains readonly access restrictions, and handles aliases, generic variance and bounds, arrays, tuples, arrows, nullish types and recursive layouts. Construction belongs to this query, outside TypeRelation; runtime descriptors remain a separate product.

An assertion warns when neither the source already establishes the target nor E(T) is a subtype of T | undefined. An instanceof expression rejects that erased target under the same conditions, because its true branch must not establish unchecked restrictions. This uses ordinary subtype proofs; it does not emulate an intersection of the source and target. Combining partial source facts with a runtime test can admit additional cases in a future proof system.

Always-failing assertions, trivial assertions, disjoint equality and approximate always-known type tests have no optional diagnostics in this implementation. Runtime assertions still execute their carrier checks and preserve operand effects. A source subtype proof alone does not justify omitting a bytecode representation guard at a member, call, argument or return boundary.

The Legacy flow helpers in body checking select conservative representable facts. They are explicitly incomplete and are not an intersection algebra. They retain independent declared binding membership, symbolic parameters and readonly restrictions; a full flow overhaul remains separate. Invalid expression recovery does not rewrite the shared declaration type.

GetApparentType retains legacy bound and normalization behavior for unmigrated consumers. It is neither E(T) nor a runtime descriptor query; new consumers must request the product they need.

Kotlin's JVM backend provides a useful ownership precedent: BridgeLowering consumes established override symbols, compares JVM methods and builds delegating IR with explicit casts. Its descriptor-based bridge criterion does not prescribe Ark dispatch behavior. The inspected source revision is 4c415e35f5a91e8384b7b8fe8d36a7560a1d1725.
