# Mutable state in frontend semantic types

This inventory describes writable fields declared by `checker::Type` and its production descendants. The hierarchy has 14 writable fields. Inherited fields are counted once, at their declaring class.

“Writable” means that the field itself can be assigned or its directly stored container can be modified through its non-const type. This includes `mutable EPtr<const ...>`: the pointer handle is writable even though its target is const. Static constants are excluded. The fixed reference `Type::domain_` is listed separately below; its binding cannot be reassigned.

## Examples of constructor-owned state

| Field | Representation | Construction and behavior |
| --- | --- | --- |
| `ExtensionFuncHelperType::classMethodType_` | `MethodType *const` | The constructor receives the selected class method group. |
| `ExtensionFuncHelperType::extensionFunctionType_` | `MethodType *const` | The constructor receives the selected extension method group. |
| `TypeParameter::declNode_` | `ir::TSTypeParameter *const` | Normal declaration setup, call-local renaming, and lambda lowering pass the declaration node to the constructor. Variance views delegate declaration lookup to their original parameter. |
| `EnumType::enumType_` | `Type *const` | The object factory resolves the explicit enum annotation before construction and passes it to the constructor; an unannotated enum receives null. |
| `EnumType::memberNameToOrdinal_` | const arena map | A file-local construction helper builds the complete name-to-ordinal table for constructor initialization. |
| `EnumType::membersValues_` | const arena vector | A file-local construction helper gathers the original value-expression pointers, retaining the count and literal-shape assertions. |

The enum tables support expression checking and lowering. Generic application substitution is computed by `BuildApplicationSubstitution` from the declaration and application arguments. Utility projections use the carrier domain.

Sources: [extension helper](../checker/types/ets/extensionFuncHelperType.h), [parameter declaration](../checker/types/ets/typeParameter.h), [parameter setup](../checker/ets/object.cpp), [renaming](../checker/ets/function.cpp), [lambda construction](../compiler/lowering/ets/lambdaLowering.cpp), [enum declaration](../checker/types/ets/enumType.h), [enum construction](../checker/types/ets/enumType.cpp), [object factory](../checker/ets/typeCreation.cpp), [application/member construction](../checker/declarations.cpp), [object specialization](../checker/types/ets/objectType.cpp).

## Writable fields by declaring class

### Type: one field inherited by every descendant

| Field | Declared type | Writers and lifetime | Semantic/cache implication |
| --- | --- | --- | --- |
| `Type::variable_` | `EPtr<varbinder::Variable>` | `SetVariable` associates a declaration binding during construction. Its assertion permits an initial binding or the same pointer, not replacement of a non-null binding. Several type factories create the semantic identity before attaching the binder variable. The `StringType` constructor copies the superclass binding directly. | Declaration provenance and lookup metadata, not a replacement for a parameter descriptor's captured type. The pointed-to binder variable remains mutable independently. Making this field const requires moving binding publication into all relevant constructors/factories. |

Source: [Type](../checker/types/type.h), with producers in [declarations](../checker/declarations.cpp), [object construction](../checker/ets/typeCreation.cpp), and individual type implementations. There is no reset/retarget operation on this field.

### ObjectType: seven fields inherited by its descendants

| Field | Declared type | Writers and lifetime | Semantic/cache implication |
| --- | --- | --- | --- |
| `ObjectType::interfaces_` | `mutable EPtr<const ArenaVector<ObjectType *>>` | `EnsureInterfacesInitialized` lazily allocates an empty list, including from const accessors. `AddInterface` copies and replaces the list when adding a distinct interface; its assertion forbids additions after `RESOLVED_INTERFACES`. | Inheritance affects subtyping. The list is construction data until interface resolution completes. Empty-list allocation may still happen on a completed type without changing its meaning; old published list contents are not edited. |
| `ObjectType::reExports_` | `mutable EPtr<ArenaVector<ObjectType *>>` | Lazy allocation through `EnsureReExportsInitialized`; `AddReExports` appends a previously absent target. Module/re-export resolution in `ets/helpers.cpp` is the production writer. | Namespace/import lookup metadata. No header-completion freeze is enforced; this is an actual growable collection retained on a type, rather than constructor-only state. |
| `ObjectType::reExportAlias_` | `mutable EPtr<ArenaMap<util::StringView, util::StringView>>` | Lazy allocation even from const lookup; `AddReExportAlias` inserts an alias mapping during module resolution. `insert` does not replace an existing key. | Namespace lookup metadata. It has no publication/freeze guard and is a candidate for ownership by module/binder resolution rather than semantic types. |
| `ObjectType::headerState_` | `ObjectFlags` | Initialized from supplied resolution bits; `MarkHeaderResolved` only ORs bits. The allowed mask is `RESOLVED_SUPER | RESOLVED_INTERFACES | RESOLVED_TYPE_PARAMS`. | Explicit completion state used by header consumers and cache validity. The mask assertion does not itself prove that each payload has been built correctly; construction owners must publish the bits at the right point. Semantic classification flags are separately const in `flags_`. |
| `ObjectType::typeArguments_` | `ArenaVector<Type *>` | The declaration header, application initialization, or utility-view factory calls `SetTypeArguments`. It asserts an empty vector and unresolved type parameters and checks argument domains/reference types. Readers receive a const vector. Empty-to-empty assignment can repeat before completion. | Generic declaration/application identity data. Recursive reservation and fresh-binder construction require identities before the full header is ready. A non-empty argument list cannot be replaced through the setter. |
| `ObjectType::superType_` | `EPtr<ObjectType>` | `SetSuperType` is called by declaration resolution, builtin construction, and header application completion. It permits initial publication or the same value; after full header completion only the same value is accepted. | An inheritance edge used by subtyping and runtime projection. The edge must be stable before judgments depending on a complete header are cached. |
| `ObjectType::enclosingType_` | `EPtr<ObjectType>` | `SetEnclosingType` publishes lexical ownership during declaration reservation and copies it into applications/views. It has the same initial/same-value and completion guards as the superclass setter. | Lexical lookup and visibility metadata. It must describe declaration ownership, not whichever checker context first requested the type. |

Sources: [ObjectType fields and guards](../checker/types/ets/objectType.h), [interface/superclass and re-export writers](../checker/types/ets/objectType.cpp), [declaration headers](../checker/ets/object.cpp), [header applications](../checker/objectHeaderConstruction.cpp), [nominal reservation](../checker/ets/typeCreation.cpp), [utility views](../checker/ets/utilityTypeHandlers.cpp), [module resolution](../checker/ets/helpers.cpp).

`StringType`, `EnumType`, `NumericEnumType`, `StringEnumType`, and `ResizableArrayType` inherit all seven fields, as well as `Type::variable_`. None declares a writable field of its own.

### TypeParameter: two fields

| Field | Declared type | Writers and lifetime | Semantic/cache implication |
| --- | --- | --- | --- |
| `TypeParameter::constraint_` | `Type *` | Either supplied by the bounded synthetic-parameter constructor, or published by `SetConstraintType` after identity reservation. The setter requires an original parameter, a null old bound, and a non-null new bound. Normal header checking, call-local renaming, and lambda fresh-binder construction are the writers. | An authoritative semantic upper bound. Null means unpublished, not `Any`. Bounds can depend on other reserved parameters, so constructing them is genuinely staged. Variance-use views read their original parameter's bound. |
| `TypeParameter::default_` | `Type *` | Supplied by the synthetic constructor or `SetDefaultType`; the setter requires an original parameter and a null old default. Normal header checking, renaming, and lambda construction publish it. Absence remains null; assigning null does not establish a non-null publication. | Default argument data can depend on other binders and is not ready merely because the identity exists. Views delegate to the original parameter. |

Sources: [parameter representation](../checker/types/ets/typeParameter.h), [bound/default setup](../checker/ets/object.cpp), [call-local renaming](../checker/ets/function.cpp), [lambda binder construction](../compiler/lowering/ets/lambdaLowering.cpp).

These fields cannot be made const by substituting placeholder bounds or copying a mutable parameter. That would change judgments. Moving their completion slots outside the type or introducing a separate construction representation requires a further ownership change. The current Partial and object-literal construction barriers postpone obligations until ordinary checking publishes these bounds; the relation does not assume that an unpublished bound satisfies a constraint.

### TypeAliasType: four fields

| Field | Declared type | Writers and lifetime | Semantic/cache implication |
| --- | --- | --- | --- |
| `TypeAliasType::isRecursive_` | `bool` | Initialized by the constructor; `MarkRecursive` sets the root declaration's bit to true when target resolution encounters an active alias identity. Applications delegate through the const `base_` link. The API has no target-completion guard. | Monotone recursion classification. Current production marking occurs during alias construction, but C++ constness does not enforce that lifetime. |
| `TypeAliasType::targetType_` | `Type *` | `SetTargetType` requires a null old target and non-null new target. Declaration interpretation and `CompleteAliasTarget` publish it after recursive identity reservation. | The semantic meaning of an alias. Unfinished recursive aliases and recursive proof assumptions are not ordinary completed cache entries. Replacing a completed target is forbidden by the setter. |
| `TypeAliasType::instantiationMap_` | `InstantiationMap` (arena unordered map from argument-key strings to alias instances) | `EmplaceInstantiatedType` grows the declaration's map with `try_emplace`; application lookups/writes delegate to `base_`. An instance can be reserved before its target is complete. Each instance physically contains a map, although shared application caching uses the root's map. | Memoization/identity reservation, not alias syntax or payload. Keys encode immutable type argument identities. This remains a mutable cache inside a semantic type and could move to compilation-owned query storage. |
| `TypeAliasType::typeArguments_` | `ArenaVector<Type *>` | `SetTypeArguments` requires an empty list and unpublished target; declaration construction uses it. `Substitute` fills a fresh instance's private vector before registering/completing the instance. Empty-to-empty assignment is possible before target publication. | Generic binder/application data that must be ready before target completion. There is no public mutable argument-list accessor. |

Sources: [alias fields and guards](../checker/types/ets/typeAliasType.h), [instance caching/substitution](../checker/types/ets/typeAliasType.cpp), [declaration interpretation](../checker/ets/typeCheckingHelpers.cpp), [target completion](../checker/ets/typeCreation.cpp).

## Coverage: every Type class

The following table records **own writable fields only**. Every descendant also inherits `Type::variable_`; object descendants additionally inherit the seven ObjectType fields above. “None” is not a claim of deep graph immutability.

| Class | Base | Own writable fields |
| --- | --- | --- |
| `AnyType` | `Type` | None |
| `ArrayType` | `Type` | None |
| `ArrowType` | `Type` | None |
| `AwaitedType` | `Type` | None |
| `BooleanType` | `Type` | None |
| `ByteType` | `Type` | None |
| `CharType` | `Type` | None |
| `DifferenceType` | `Type` | None |
| `DoubleType` | `Type` | None |
| `EnumType` | `ObjectType` | None |
| `ExtensionFuncHelperType` | `Type` | None |
| `FloatType` | `Type` | None |
| `IntType` | `Type` | None |
| `IntersectionType` | `Type` | None |
| `LongType` | `Type` | None |
| `MethodType` | `Type` | None |
| `NeverType` | `Type` | None |
| `NullType` | `Type` | None |
| `NumericEnumType` | `EnumType` | None |
| `ObjectType` | `Type` | `interfaces_`, `reExports_`, `reExportAlias_`, `headerState_`, `typeArguments_`, `superType_`, `enclosingType_` |
| `ReadonlyType` | `Type` | None |
| `ResizableArrayType` | `ObjectType` | None |
| `ReturnTypeUtilityType` | `Type` | None |
| `ShortType` | `Type` | None |
| `StringEnumType` | `EnumType` | None |
| `StringType` | `ObjectType` | None |
| `TupleType` | `Type` | None |
| `Type` | — | `variable_` |
| `TypeAliasType` | `Type` | `isRecursive_`, `targetType_`, `instantiationMap_`, `typeArguments_` |
| `TypeError` | `Type` | None |
| `TypeParameter` | `Type` | `default_`, `constraint_` |
| `UndefinedType` | `Type` | None |
| `UnionType` | `Type` | None |
| `VoidType` | `Type` | None |
| `WildcardType` | `Type` | None |

## Const handles still reach mutable objects

`Type::domain_` is a fixed `const GlobalTypeContext &` binding; it is not an assignable field. The context owns mutable caches and construction services with a compilation/recheck lifetime. It is outside this field count.

Constness here is shallow. A const pointer or a const vector of `Type *` does not freeze the referenced type. Likewise, const declaration pointers, `Type::variable_`, enum value-expression pointers, and `Signature`'s function/binding links lead to AST or binder metadata that lowerings and checking can update. `StringView` and other handles also refer to separately owned storage. The inventory distinguishes fixed field identity from the mutability of those reachable objects.

`ArrowType` embeds one const `Signature`; `MethodType` has a const signature collection containing pointers to const signatures. Their own signature shapes are fixed. `Signature`, `SignatureInfo`, binder variables, and AST nodes are not Type descendants and are not silently included in the 14-field count.

## Type-system state owned outside Type

This inventory does not imply that all mutable type-system state resides in these fields. [GlobalTypeContext](../checker/typeContext.h) and [TypeCheckRootContext](../checker/typeCheckRootContext.h) own caches and construction bookkeeping. [ObjectMemberStorage](../checker/objectMembers.h) owns active builders and completed member/constructor records, including dependency tokens. [RuntimeTypeQuery](../checker/typeErasure.h) owns representation queries. Pending header applications and incomplete alias/binder obligations belong to construction operations. These owners require their own lifetime audits if the scope expands beyond fields of Type descendants.
