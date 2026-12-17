# Lowering Agent Guide

Use this file for work under `compiler/lowering/` together with the repository-level `AGENTS.md`.

## Core Metadata

| Attribute | Value |
|-----------|--------|
| **Name** | Compiler Lowering |
| **Purpose** | Transforms **high-level syntax** into **low-level syntax**; both input and output are **AST trees** (AST → AST). Desugaring (e.g. syntax sugar, lambdas) is implemented here. Phases are split into **pre-checker** and **post-checker** phases. |
| **Primary Language** | C++ |

## Directory Layout

```
compiler/lowering/
├── phase.*, checkerPhase.*, plugin_phase.*   # Phase framework and plugins
├── resolveIdentifiers.*, scopesInit/        # Identifier resolution and scope initialization
├── util.*, util-inl.h                    # Lowering utilities
└── ets/               # ETS-specific lowering
    ├── *Lowering.cpp/h    # Literals, lambda, enum, optional, rest/spread, boxing, etc.
    ├── *Phase.cpp/h      # Destructuring, decl gen, primitive conversion, etc.
    ├── topLevelStmts/    # Top-level statement handling
    └── Other helpers (boxingForLocals, etc.)
```

## Ways to Create AST Nodes

| Method | Description | Typical use |
|--------|--------------|-------------|
| **ArenaAllocator::New\<T\>(...)** | Allocate node via static allocator API (no allocator instance needed) | `ArenaAllocator::New<ir::Identifier>(...)`, `ArenaAllocator::New<ir::OpaqueTypeNode>(...)`; e.g. boxingForLocals, restArgsLowering |
| **ctx->AllocNode\<T\>(...) / checker->AllocNode\<T\>(...)** | Allocate via Context/Checker allocator | arrayLiteralLowering, implicitConversionLowering, fixedarrayLowering (OpaqueTypeNode, BlockExpression, etc.) |
| **parser->CreateFormattedExpression(str, nodes) / CreateFormattedStatement** | Template string → AST: source snippet with placeholders (e.g. `"let @@I1 = new Array<@@T2>(@@E3);"`), `@@I`/`@@T`/`@@E` for identifier/type/expression; parser parses to AST | arrayLiteralLowering, objectLiteralLowering, restArgsLowering, defaultParametersLowering, fixedarrayLowering |
| **Gensym(allocator)** | Unique temporary identifier node (`ir::Identifier`), prefix `gensym%%_` | Use with CreateFormatted* as temp names; see util.h/util.cpp |

Prefer **CreateFormatted*** + **Gensym** for full statements/expressions; use **AllocNode** / **ArenaAllocator::New** for single nodes or small trees. Set `SetParent`/`SetRange` on new nodes, then re-bind/re-check as needed (see below).

## Re-binding and Re-checking New Nodes After Checker

Post-checker phases that **create new AST nodes** must run **scope setup, identifier binding, and type checking** on them. Options (all in `compiler/lowering/util.h` / `util.cpp`):

| Method | When to use | Steps (summary) |
|--------|-------------|----------------|
| **CheckLoweredNode(varBinder, checker, node)** | **Brand-new subtree** (no existing type/binding); full bind + check | RefineSourceRanges → RunExternalNode → ResolveReferencesForScopeWithContext → enter the bound scope and start a fresh FlowScope → node->Check(checker). No ClearTypesVariablesAndScopes. Optional CheckedInitializers attach existing checked expressions after binding. |
| **BindLoweredNode(varBinder, node)** | Binding only, no type check | RefineSourceRanges → RunExternalNode → ResolveReferencesForScopeWithContext; optional CheckedInitializers then publish temporary types and attach checked source inputs. |
| **Manual**: scope + RunExternalNode + ResolveReferences + Check | Custom binding or checking order | LexicalScope::Enter; RunExternalNode; ResolveReferencesForScope or WithContext; enter the bound scope and start a fresh FlowScope; node->Check(checker). See objectLiteralLowering, lambdaLowering. |
| **Rebind(phaseManager, varBinder, node)** | **Existing node**: clear then re-bind (for Program: CleanUp + RebindPhases) | Program: clear externals, ClearHelper, varBinder->CleanUp, RebindPhases. Else: ClearTypesVariablesAndScopes → RunExternalNode → ResolveReferencesForScopeWithContext. Returns scope. |
| **Recheck(phaseManager, varBinder, checker, node)** | **Existing node**: full re-bind + re-check (subtree rewritten) | RefineSourceRanges; if Program then RecheckProgram; else Rebind, enter the bound scope, start a fresh FlowScope and check the node. Reserved for public AST edits; compiler lowerings use explicit generated-node binding. |

**RunExternalNode** builds scope for a new subtree. **ResolveReferencesForScope(WithContext)** resolves its identifiers. Attach the subtree to its destination before binding. Before **Check**, enter the bound scope using **ScopeContext** and start a fresh **FlowScope**. The checker derives the enclosing declaration from the bound syntax.

## Phase: Core AST Transformation Mechanism

- **Phase**: Each phase is an **AST transformer**: input AST → (transform) → output AST. An ordered sequence of phases lowers high-level AST to a lower-level form.
- **Execution**: Precondition → Perform → Postcondition. Ensures the phase can run and its output is valid for the next phase or compiler/core.
- **Timing**: **Pre-checker phases** (scope/identifier setup, some desugaring) and **post-checker phases** (code injection and restructuring using type info).
- **By role**: Core (TopLevelStatements, ScopesInitPhase, ResolveIdentifiers, CheckerPhase); desugaring (DefaultParametersLowering, OptionalLowering, SpreadConstructionPhase, …); code injection (ObjectLiteralLowering, UnboxPhase, UnionLowering, …); restructuring (LambdaConversionPhase, AsyncMethodLowering, GenericBridgesPhase, …).
- **Plugins**: plugins-after-parse, plugins-after-bind, plugins-after-check, plugins-after-lowering.
- **Debug helper**: `--dump-ets-src-before-phases=PhaseId`, `--dump-ets-src-after-phases=PhaseId`;

## Placement and Execution Rules

- **Before checker**: limit to syntax desugaring and structural simplification that does not require inferred types.
- **After checker**: use for type-dependent transforms; re-bind/re-check created or rewritten subtrees.
- **Program coverage**:
  - If a lowering only rewrites function bodies and does not change externally visible declarations, prefer body-only execution strategy (`PhaseForBodies`) except stdlib-special flows.
  - If a lowering changes externally visible declarations, run it for main program and dependencies (`PhaseForDeclarations`).
- **AST API usage**: prefer `Iterate*`/`TransformChildren*` traversal APIs, state explicit preconditions/postconditions, and keep checker free of structural AST mutations.

### Phase Quick Reference

**1. Core**: TopLevelStatements, ScopesInitPhase, ResolveIdentifiers, CheckerPhase.
**2. Desugaring**: DefaultParametersLowering, OptionalLowering, OpAssignmentLowering, SpreadConstructionPhase, BinaryExpressionLowering, OptionalArgumentsLowering, RestArgsLowering.
**3. Code injection**: UnboxPhase, BoxingForLocals, ArrayLiteralLowering, ObjectLiteralLowering, InterfaceObjectLiteralLowering, UnionLowering.
**4. Restructuring**: LambdaConversionPhase, AsyncMethodLowering, EnumLoweringPhase, GenericBridgesPhase.
**5. Special/optimization**: ConstantExpressionLowering, ResizableArrayConvert, StringConstantsLowering.
**6. Language features**: ObjectIndexLowering, ObjectIteratorLowering, LateInitializationConvert.

## Responsibilities

- **Phase ordering**: Pre-checker and post-checker phases; order and dependencies via phase/checkerPhase.
- **High-level → low-level**: AST-to-AST transforms (desugaring, lambda, literals, rest/spread, optional args, enum, map literals, generic bridges).
- **Scope**: Scope initialization phases (scopesInit, savedBindingsCtx) feed compiler/core for register allocation and emission.

## Dependencies

- **Used by**: compiler/core.
- **Depends on**: checker, varbinder, ir (AST), util.

## Extending or Modifying

- **New phase**: Add `*Phase.cpp` under `ets/` or this dir; implement Precondition/Perform/Postcondition; register and set order (pre- vs post-checker).
- **New syntax transform**: Implement AST→AST in the right `*Lowering.cpp` or in a phase’s Perform; keep consistency with checker type information.
