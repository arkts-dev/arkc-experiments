# Documentation Index

- `docs/frontend-onboarding.md`: frontend onboarding, workflow, rules, and test strategy.
- `docs/cheatsheet.md`: practical compile/run/disasm cheat sheet.
- [Frontend memory](memory.md) describes arena ownership, buffer lifetimes and per-store metrics.
- [Memory audit](memory-audit.md) compares layouts, lifetimes and Release measurements with the previous frontend.
- [Empty file and Billboard](empty-and-billboard.md) breaks down the cost of standard declarations, scopes and signature construction.
- [AST ownership](ast-ownership.md) covers phase boundaries, structural edits, semantic facts and lifetimes.
- [AST verification](ast-verification.md) reports interpreter coverage, object sizes and paired compiler measurements.
- [Type judgments and erased dispatch](type-judgments.md): source relations, conversions and Ark bridge contracts.
- [Mutable state in semantic types](type-mutability.md): complete writable-field inventory, construction lifetimes, and const-state cleanup.
- [Frontend phases](lowering-phases.md) describes desugaring, binding, constant evaluation and typed bodies.
- [Lowering verification](lowering-verification.md) compares interpreter results, compiler work and paired measurements.
- [Object literal implementations](literal-implementations.md) covers ownership, binary compatibility and ArkUI3 code size.
- [Declaration builds and static O1 emission](declaration-compilation.md) covers ArkUI3 rebuilds, bytecode optimization and measured results.
- [Compiled interface measurements](compiled-interface-measurements.md) compares Release O1 time, memory, output sizes and parsing as unused APIs grow.
- `docs/import_export.md`: import/export and module handling design notes.
- `AGENTS.md`: repository-wide frontend guardrails for spec alignment and review gates.
- `*/AGENTS.md`: closest component guide takes precedence for local changes.

For agent-specific behavior while editing docs, see `docs/AGENTS.md`.
