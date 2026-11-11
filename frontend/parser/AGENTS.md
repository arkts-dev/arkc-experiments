# Parser Agent Guide

Use this file for work under `parser/` together with the repository-level `AGENTS.md`.

## Core Metadata

| Attribute | Value |
|-----------|--------|
| **Name** | Parser |
| **Purpose** | Parses a token stream into an AST and maintains parse context and the program root. Day-to-day changes apply only to **ETS** (Parser, parser*.cpp); TS/JS/AS are **out of scope**. |
| **Primary Language** | C++ |

## In-Scope (Primary Modification Target)

- **New syntax and features start here**: When adding ETS syntax or language features, **first** add parsing in **Parser** (especially **Parser** / **Parser*.cpp**) to produce the corresponding AST; varbinder, checker, and lowering then consume it.
- **Only Parser and ETS parse logic** are modified in practice; TSParser, JSParser, ASparser, and shared expression/statement parsers are **out of scope**.

## Parser Structure

Parser is the concrete ETS parser in parser.h. Shared grammar helpers and ETS grammar live in its implementation files (parserCore.cpp, expressionParser.cpp, statementParser.cpp, parserTypeGrammar.cpp, and parser*.cpp). There are no language-specific parser subclasses. Preserve ETS grammar, recovery and formatted-source parsing when changing these helpers.

## Syntax Only; Error Kind

- **This component does syntax parsing only**: token stream → AST. It does not perform type checking or symbol resolution (no semantic analysis).
- **All errors reported here are syntax errors** (invalid token, grammar violation, bracket mismatch, etc.). **No semantic errors**; those (type mismatch, undefined variable, duplicate definition, etc.) are reported in the **checker** stage.

## Directory Layout

```
parser/
├── *Parser*.cpp, *.h    # Per-language parser entry; [in scope] Parser; TSParser/JSParser/ASparser rarely changed
├── parser*.cpp       # [in scope] ETS: expressions, statements, types, classes, enums, namespaces, annotations
├── context/             # Parse context (parserContext, classPrivateContext)
├── program/             # Program root, declaration cache, entity name access
├── expressionParser.cpp / statementParser.cpp   # Shared expression/statement parsing
├── Parser*.cpp     # Typed parsing and error handling
├── JsdocHelper.*        # JSDoc parsing
└── parserImpl.* / parserForwards.h   # Shared implementation; changes affect all languages—modify with care
```

## Responsibilities

- **Grammar**: Parser parses ETS declarations, expressions, statements, and type annotations into AST nodes matching `ir`; other language parsers are rarely changed.
- **Context and scope**: `context/` holds parse state and private-member context; `program/` holds the root Program and declaration cache.
- **Errors and recovery**: ThrowingTypedParser and related types unify error handling and recovery.

## Spec and AST Coupling Rules

- **Grammar changes**: Compare the parser and the formal grammar, document discrepancies and include parser regressions for behavior changes.
- **Grammar/AST parity**:
  - If grammar for a feature exists but no corresponding AST node exists, re-check the design with frontend owners.
  - If a new AST node is introduced without grammar basis in spec, re-check the design with frontend owners.
- **AST verifier follow-up**: If a parser bug allowed an invalid AST to pass verification, update `ast_verifier/` in the same patch.
- **Node allocation**: Prefer `AllocNode<T>()` when creating parser-owned AST nodes.
- **Type annotations**: Parse type annotations through parser type-annotation entry points (for ETS this typically flows through `ParseTypeAnnotation(...)`).

## Dependencies

- **Used by**: varbinder, checker, compiler, driver.
- **Depends on**: lexer (token stream), ir (AST node definitions), util.

## Extending or Modifying

- **New ETS syntax**: Add parse branches in **Parser*.cpp**; add or reuse AST node types in `ir` if needed. Other language parse paths are out of scope.
- **Parse context**: When extending `context/` or `program/`, keep behavior consistent with varbinder/checker; if changes are ETS-only, limit them to ETS parse entry points and context.
