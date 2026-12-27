# Lowering Agent Guide

Use this file for work under `compiler/lowering/` together with the repository-level `AGENTS.md`.

## Core Metadata

| Attribute | Value |
|-----------|--------|
| **Name** | Compiler Lowering |
| **Purpose** | Prepare syntax and declarations for binding and checking, then lower executable bodies to typed IR. |
| **Primary Language** | C++ |

## Directory Layout

```
compiler/lowering/
├── phase.*, checkerPhase.*, plugin_phase.*   # Phase framework and plugins
├── resolveIdentifiers.*, scopesInit/        # Identifier resolution and scope initialization
├── util.*                                 # Lowering utilities
└── ets/               # ETS-specific lowering
    ├── syntaxLowering.*   # Source desugaring before scope creation
    ├── enumLowering.*     # Enum declarations and implicit successors
    ├── declGenPhase.*     # Declaration output
    ├── topLevelStmts/    # Top-level statement handling
    └── Other helpers (boxingForLocals, etc.)
```

## Ways to Create AST Nodes

| Method | Description | Typical use |
|--------|--------------|-------------|
| **ctx->AllocNode\<T\>(...) / checker->AllocNode\<T\>(...)** | Allocate a node in the compilation arena | Field accessors and initialized array calls |
| **parser->CreateFormattedExpression(str, nodes)** | Parse a source snippet with placeholders for existing nodes | Anonymous constant exports |
| **Gensym(context)** | Unique temporary identifier node (`ir::Identifier`) | Default parameters and method bridges |

Prefer formatted construction and `Gensym` for full statements and expressions.
Use `AllocNode` for single nodes or small trees. Set the parent and source
range on new nodes. Bind and check the new declarations as described below.

## Binding and checking generated declarations

Post-checker phases that **create new AST nodes** must run **scope setup, identifier binding, and type checking** on them. Options (all in `compiler/lowering/util.h` / `util.cpp`):

| Method | When to use | Steps (summary) |
|--------|-------------|----------------|
| **CheckLoweredNode(varBinder, checker, node)** | **Brand-new subtree** (no existing type/binding); full bind + check | RefineSourceRanges → RunExternalNode → ResolveReferencesForScopeWithContext → enter the bound scope and start a fresh FlowScope → node->Check(checker). No ClearTypesVariablesAndScopes. Optional CheckedInitializers attach existing checked expressions after binding. |
| **BindLoweredNode(varBinder, node)** | Binding only, no type check | RefineSourceRanges → RunExternalNode → ResolveReferencesForScopeWithContext; optional CheckedInitializers then publish temporary types and attach checked source inputs. |
| **Manual**: scope + RunExternalNode + ResolveReferences + Check | Custom binding or checking order | LexicalScope::Enter; RunExternalNode; ResolveReferencesForScope or WithContext; enter the bound scope and start a fresh FlowScope; node->Check(checker). See objectLiteralLowering, lambdaLowering. |

**RunExternalNode** builds scope for a new subtree. **ResolveReferencesForScope(WithContext)** resolves its identifiers. Attach the subtree to its destination before binding. Before **Check**, enter the bound scope using **ScopeContext** and start a fresh **FlowScope**. The checker derives the enclosing declaration from the bound syntax.

## Phase: Core AST Transformation Mechanism

- Bind and check source syntax before constructing typed bodies. Executable
  bodies reach the instruction emitter through typed IR.
- **Execution**: Precondition → Perform → Postcondition. Ensures the phase can run and its output is valid for the next phase or compiler/core.
- **Timing**: **Pre-checker phases** (scope/identifier setup, some desugaring) and **post-checker phases** (code injection and restructuring using type info).
- [Frontend phases](../../docs/lowering-phases.md) describes the source and typed transformations.
- **Plugins**: plugins-after-parse and plugins-after-check.
- **Debug helper**: `--dump-ets-src-before-phases=PhaseId`, `--dump-ets-src-after-phases=PhaseId`;

## Placement and Execution Rules

- **Before checker**: limit to syntax desugaring and structural simplification that does not require inferred types.
- **After checking**: preserve selected types, bindings, calls and evaluation
  order. Prefer generating typed operations directly. Keep repair paths limited
  to users that still require them.
- **Program coverage**:
  - If a lowering only rewrites function bodies and does not change externally visible declarations, prefer the programs selected for emission (`PhaseForProgramsToBeEmitted`) except stdlib-special flows.
  - If a lowering changes externally visible declarations, run it for the main program and dependencies (`PhaseForSourcePrograms` for source and handwritten declarations, `PhaseForAllPrograms` when binary declarations are relevant).
- **AST API usage**: prefer `Iterate*`/`TransformChildren*` traversal APIs, state explicit preconditions/postconditions, and keep checker free of structural AST mutations.

### Phase Quick Reference

See [GetPhaseList](phase.cpp) for the execution order. `SyntaxLowering`
includes optional chains. [Constant facts](../../checker/constantFacts.cpp)
belong to checking. [Typed body construction](../tir/build.cpp) joins
adjacent constant string parts. `InterfaceObjectLiteralLowering` prepares
implementations before `MethodBridgesPhase` and `UnboxPhase`.

## Responsibilities

- **Phase ordering**: Pre-checker and post-checker phases; order and dependencies via phase/checkerPhase.
- **Lowering** prepares declarations and builds executable operations from checked expressions.
- **Scope** initialization supplies bindings for later phases and emission.

## Dependencies

- **Used by**: compiler/core.
- **Depends on**: checker, varbinder, ir (AST), util.

## Extending or Modifying

- **New phase**: Add `*Phase.cpp` under `ets/` or this dir; implement Precondition/Perform/Postcondition; register and set order (pre- vs post-checker).
- **New syntax transform**: Implement AST→AST in the right `*Lowering.cpp` or in a phase’s Perform; keep consistency with checker type information.
