/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// The DEAL front end, tested against the spec's grammar rather than against
// itself: one test per group of productions, and a table of faults whose message
// is asserted, because the message *is* the interface — it goes back to whoever
// wrote the source as the thing to fix.
//
// The tree is what is asserted here, not a side effect of compiling it. That is
// the point of the phase split: a construct is read correctly long before any
// back end can run it, and a test that went through the compiler could not tell
// "the parser does not read this" from "the compiler cannot lower it".

import { Assert, suite, test } from "@koalaui/harness"
import {
    DealComment, DealCommentKind, DealExpr, DealExprKind, DealFile, DealStmt, DealStmtKind, DealType,
    DealTypeKind, parseDealFile, parseDealFileCollecting,
} from "../lib/deal-ast"
import { DealDiagnostic } from "../lib/deal-diagnostics"

/** The tree as text, parenthesised: precedence is visible instead of implied. */
function render(expression: DealExpr | undefined): string {
    if (expression === undefined) return "·"
    const kind = expression.kind
    if (kind === DealExprKind.Name) return expression.name
    if (kind === DealExprKind.IntLiteral) return `${expression.intValue}`
    if (kind === DealExprKind.NumberLiteral) return `${expression.numberValue}`
    if (kind === DealExprKind.StringLiteral) return `"${expression.stringValue}"`
    if (kind === DealExprKind.Bool) return expression.boolValue ? "true" : "false"
    if (kind === DealExprKind.Null) return "null"
    if (kind === DealExprKind.Unary) return `(${expression.name}${render(expression.target)})`
    if (kind === DealExprKind.Await) return `(await ${render(expression.target)})`
    if (kind === DealExprKind.Binary) {
        return `(${render(expression.left)} ${expression.name} ${render(expression.right)})`
    }
    if (kind === DealExprKind.Assign) return `(${render(expression.target)} = ${render(expression.value)})`
    if (kind === DealExprKind.Member) return `${render(expression.target)}.${expression.name}`
    if (kind === DealExprKind.Index) return `${render(expression.target)}[${render(expression.index)}]`
    if (kind === DealExprKind.Call) {
        let written = `${render(expression.target)}(`
        for (let i = 0; i < expression.elements.length; i++) {
            if (i > 0) written += ", "
            written += render(expression.elements[i])
        }
        return written + ")"
    }
    if (kind === DealExprKind.Template) {
        let written = "`"
        for (let i = 0; i < expression.elements.length; i++) {
            written += expression.texts[i] + "${" + render(expression.elements[i]) + "}"
        }
        return written + expression.texts[expression.texts.length - 1] + "`"
    }
    if (kind === DealExprKind.Has) return `(has ${render(expression.target)}.${expression.name})`
    if (kind === DealExprKind.Array) {
        let written = "["
        for (let i = 0; i < expression.elements.length; i++) {
            if (i > 0) written += ", "
            written += render(expression.elements[i])
        }
        return written + "]"
    }
    if (kind === DealExprKind.ObjectLiteral) {
        let written = "{"
        for (let i = 0; i < expression.properties.length; i++) {
            if (i > 0) written += ", "
            written += `${expression.properties[i].name}: ${render(expression.properties[i].value)}`
        }
        return written + "}"
    }
    if (kind === DealExprKind.Function) return "(function …)"
    return "…"
}

/** The expression of the *first* statement of the *first* function, rendered. */
function firstBody(source: string): string {
    const file = parseDealFile(source, "t")
    const fn = file.functions[0]
    // @SuppressWarnings("constant-condition")
    Assert.isTrue(fn !== undefined)
    const statement: DealStmt = fn.body[0]
    if (statement.kind === DealStmtKind.Let) return render(statement.value)
    if (statement.kind === DealStmtKind.Return) return render(statement.value)
    return render(statement.value)
}

/** The message a source is refused with, or `""` when it parses. */
function refusal(source: string, declarationFile: boolean = false): string {
    try {
        parseDealFile(source, "t", declarationFile)
        return ""
    } catch (error) {
        return `${error}`
    }
}

/** A source that must not parse, and a fragment its message must carry. */
function refused(source: string, fragment: string): void {
    const message = refusal(source)
    Assert.isTrue(message.includes(fragment), `expected '${fragment}' in: '${message}'`)
}

/** The diagnostic a source is refused with, or `undefined` when it parses. */
function diagnosticOf(source: string): DealDiagnostic | undefined {
    try {
        parseDealFile(source, "t")
        return undefined
    } catch (error) {
        return error instanceof DealDiagnostic ? error : undefined
    }
}

/**
 * The code a source is refused with, checked against the whole table at once: a
 * table-driven test that stopped at the first wrong row would hide the rest, and
 * the rows are independent.
 */
function checkCodes(rows: CodeRow[]): void {
    let wrong = ""
    for (const row of rows) {
        const found = diagnosticOf(row.source)
        const got = found === undefined ? "(parsed)" : found.errorCode
        if (got !== row.code) {
            wrong += `\n  expected ${row.code}, got ${got}: ${row.source}`
        }
    }
    Assert.isTrue(wrong.length === 0, `the diagnostic codes were not as expected:${wrong}`)
}

/** One row: a source that must be refused, and the code it must carry. */
class CodeRow {
    readonly source: string
    readonly code: string

    constructor(source: string, code: string) {
        this.source = source
        this.code = code
    }
}

function type(source: string): DealType {
    const file: DealFile = parseDealFile(`export function f(a: ${source}): null {\n}\n`, "t")
    return file.functions[0].params[0].type
}

export function main(): void {
    suite("the DEAL front end: the spec's grammar, production by production") {
        test("a file is imports, then declarations") {
            const file = parseDealFile(`import * as console from "std/console";

export class Point {
  x: int = 0;
  y: int = 0;
}

function helper(n: int): int {
  return n;
}

export async function go(): null {
}
`, "mod")
            Assert.equal(file.imports.length, 1)
            Assert.equal(file.imports[0].alias, "console")
            Assert.equal(file.imports[0].path, "std/console")
            Assert.equal(file.classes.length, 1)
            Assert.equal(file.classes[0].name, "Point")
            Assert.equal(file.classes[0].fields.length, 2)
            Assert.equal(file.classes[0].fields[1].name, "y")
            Assert.equal(file.functions.length, 2)
            Assert.isTrue(file.functions[0].exported === false)
            Assert.isTrue(file.functions[1].exported)
            Assert.isTrue(file.functions[1].isAsync)
            Assert.equal(file.moduleName, "mod")
            Assert.isTrue(file.functionNamed("helper") !== undefined)
            Assert.isTrue(file.classNamed("Point") !== undefined)
            Assert.isTrue(file.functionNamed("missing") === undefined)
        }

        test("an import after a declaration is refused, and so is a stray word") {
            refused("function f(): null {\n}\nimport * as c from \"std/console\";\n",
                "an 'import' must come before any declaration")
            refused("banana\n", "expected 'function', 'class' or 'import' at the top level")
            refused("export let x: int = 1;\n", "expected 'function' or 'class' after 'export'")
        }

        test("a class is sealed: fields, no methods, no inheritance") {
            const klass = parseDealFile("export class Task {\n  id: int = 0;\n  done?: boolean;\n}\n", "t").classes[0]
            Assert.equal(klass.fields.length, 2)
            Assert.isTrue(klass.fields[1].optional)
            Assert.isTrue(klass.fields[1].initial === undefined)
            refused("class T {\n  run(): int { return 1; }\n}\n", "classes are sealed records and have no methods")
            refused("class T extends U {\n}\n", "the language has no inheritance")
        }

        test("a declaration without a body is read, and marked as one") {
            const file = parseDealFile(`export function log(x: string): null;
`, "std/console")
            Assert.equal(file.functions.length, 1)
            Assert.isTrue(file.functions[0].external)
            Assert.equal(file.functions[0].body.length, 0)
            // The same text in a file that is not a declaration file still parses:
            // *where* a body-less declaration may appear is a checker's rule.
            Assert.isTrue(parseDealFile("function f(): null;\n", "t").functions[0].external)
        }

        test("every type the spec lists, and the two constructors") {
            Assert.isTrue(type("int").kind === DealTypeKind.Integer)
            Assert.isTrue(type("number").kind === DealTypeKind.Real)
            Assert.isTrue(type("string").kind === DealTypeKind.Text)
            Assert.isTrue(type("boolean").kind === DealTypeKind.Bool)
            Assert.isTrue(type("bytes").kind === DealTypeKind.Bytes)
            Assert.isTrue(type("table").kind === DealTypeKind.Table)
            Assert.isTrue(type("Error").kind === DealTypeKind.Error)
            Assert.isTrue(type("null").kind === DealTypeKind.Null)
            Assert.isTrue(type("Task").kind === DealTypeKind.Named)
            Assert.equal(type("Task").text(), "Task")
            // A module-qualified name is a name, not a field access.
            Assert.equal(type("M.Imported").name, "M.Imported")
            // Array, and arrays of arrays.
            Assert.isTrue(type("int[]").kind === DealTypeKind.Array)
            Assert.equal(type("int[][]").text(), "int[][]")
            // Nullable, both spellings, and the same type either way.
            Assert.equal(type("string | null").text(), "string | null")
            Assert.equal(type("null | string").text(), "string | null")
            Assert.isTrue(type("Task | null").kind === DealTypeKind.Nullable)
            // A function type, and the async form.
            const fn = type("(x: int) => int")
            Assert.isTrue(fn.kind === DealTypeKind.Function)
            Assert.equal(fn.params.length, 1)
            Assert.equal(fn.params[0].name, "x")
            Assert.equal(fn.text(), "(x: int) => int")
            Assert.isTrue(type("async (s: string) => string").isAsync)
            Assert.isTrue(type("() => null").params.length === 0)
            refused("export function f(a: (int) => int): null {\n}\n", "before the type of parameter 'int'")
        }

        test("a union that is not '| null' is refused, once") {
            refused("export function f(a: int | string): null {\n}\n", "only '| null' is a union in DEAL")
            refused("export function f(a: int | null | null): null {\n}\n", "'| null' may appear once")
            refused("export function f(a: int |): null {\n}\n", "only '| null' is a union in DEAL")
        }

        test("parameters and the return type are declared, not inferred") {
            refused("export function f(a): null {\n}\n", "before the type of parameter 'a'")
            refused("export function f() {\n}\n", "a DEAL function always declares one")
            refused("export function f(a: int) {\n}\n", "a DEAL function always declares one")
        }

        test("statements: declaration, assignment, control flow, jumps") {
            const body = (source: string): DealStmt[] => parseDealFile(source, "t").functions[0].body
            const statements = body(`export function f(x: int): int {
  let y: int = x;
  y = y + 1;
  if (y > 1) {
    return y;
  } else if (y < 0) {
    return 0;
  } else {
    y = 0;
  }
  while (y < 10) {
    y = y + 1;
  }
  for (let i: int = 0; i < 3; i = i + 1) {
    y = y + i;
  }
  for (let v: int of [1, 2]) {
    y = y + v;
  }
  if (y === 0) {
    break;
  }
  continue;
  return y;
}
`)
            Assert.equal(statements.length, 9)
            Assert.isTrue(statements[0].kind === DealStmtKind.Let)
            Assert.isTrue(statements[0].type?.kind === DealTypeKind.Integer)
            Assert.isTrue(statements[1].kind === DealStmtKind.Assign)
            Assert.equal(render(statements[1].target), "y")
            Assert.isTrue(statements[2].kind === DealStmtKind.If)
            Assert.equal(statements[2].elseBody.length, 1)
            Assert.isTrue(statements[2].elseBody[0].kind === DealStmtKind.If)
            Assert.isTrue(statements[3].kind === DealStmtKind.While)
            const forC = statements[4]
            Assert.isTrue(forC.kind === DealStmtKind.For)
            Assert.equal(render(forC.init?.value), "0")
            Assert.equal(render(forC.value), "(i < 3)")
            Assert.equal(render(forC.update?.value), "(i + 1)")
            const forOf = statements[5]
            Assert.isTrue(forOf.kind === DealStmtKind.ForOf)
            Assert.equal(forOf.name, "v")
            Assert.equal(forOf.type?.text(), "int")
            Assert.equal(render(forOf.value), "[1, 2]")
            Assert.isTrue(statements[6].body[0].kind === DealStmtKind.Break)
            Assert.isTrue(statements[7].kind === DealStmtKind.Continue)
        }

        test("a body is a block: 'if (x) return;' is not DEAL") {
            refused("export function f(x: int): int {\n  if (x > 0) return 1;\n  return 0;\n}\n",
                "the body of an 'if' is a block")
            refused("export function f(x: int): int {\n  while (x > 0) x = x - 1;\n  return 0;\n}\n",
                "the body of a 'while' is a block")
        }

        test("try / catch, throw, delete and a bare block") {
            const statements = parseDealFile(`export function f(t: table): null {
  try {
    throw 1;
  } catch (e) {
    delete t.key;
  }
  {
    let inner: int = 1;
  }
}
`, "t").functions[0].body
            Assert.isTrue(statements[0].kind === DealStmtKind.Try)
            Assert.equal(statements[0].name, "e")
            Assert.isTrue(statements[0].body[0].kind === DealStmtKind.Throw)
            Assert.isTrue(statements[0].catchBody[0].kind === DealStmtKind.Delete)
            Assert.equal(render(statements[0].catchBody[0].target), "t.key")
            Assert.isTrue(statements[1].kind === DealStmtKind.Block)
            Assert.equal(statements[1].body.length, 1)
            refused("export function f(): null {\n  try {\n  } finally {\n  }\n}\n",
                "a 'try' needs a 'catch' — DEAL has no 'finally'")
            refused("export function f(t: table): null {\n  delete t;\n}\n",
                "'delete' removes a table field or an array element")
        }

        test("expressions: the precedence table, as a table") {
            const cases: string[] = [
                "let r = a + b * c; ==> (a + (b * c))",
                "let r = a * b + c; ==> ((a * b) + c)",
                "let r = a - b - c; ==> ((a - b) - c)",
                "let r = a ** b ** c; ==> (a ** (b ** c))",
                "let r = -a ** b; ==> ((-a) ** b)",
                "let r = a + b > c; ==> ((a + b) > c)",
                "let r = a > b === c; ==> ((a > b) === c)",
                "let r = a === b && c !== d; ==> ((a === b) && (c !== d))",
                "let r = a && b || c; ==> ((a && b) || c)",
                "let r = !a || b; ==> ((!a) || b)",
                "let r = a % b * c; ==> ((a % b) * c)",
                "let r = (a + b) * c; ==> ((a + b) * c)",
            ]
            for (const one of cases) {
                const parts = one.split(" ==> ")
                const rendered = firstBody(`export function f(a: int, b: int, c: int, d: int): null {\n  ${parts[0]}\n}\n`)
                Assert.equal(rendered, parts[1])
            }
        }

        test("expressions: primary and postfix") {
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = a.b.c;\n}\n"), "a.b.c")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = a[0][b];\n}\n"), "a[0][b]")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = f(1, g(2));\n}\n"), "f(1, g(2))")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = f();\n}\n"), "f()")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = m.f(1).g;\n}\n"), "m.f(1).g")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = true;\n}\n"), "true")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = null;\n}\n"), "null")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = -1;\n}\n"), "(-1)")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = [1, 2, 3,];\n}\n"), "[1, 2, 3]")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = { x: 1, y: 2 };\n}\n"), "{x: 1, y: 2}")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = has (a.b);\n}\n"), "(has a.b)")
        }

        test("numeric literals keep their value, not their spelling") {
            const value = parseDealFile("export function f(): null {\n  let r = 1.5e3;\n}\n", "t")
                .functions[0].body[0].value!
            Assert.isTrue(value.kind === DealExprKind.NumberLiteral)
            Assert.equal(value.numberValue, 1500.0)
            // The 32-bit boundary is spellable, and one past it is not.
            const whole = parseDealFile("export function f(): null {\n  let r = 2147483647;\n}\n", "t")
                .functions[0].body[0].value!
            Assert.isTrue(whole.kind === DealExprKind.IntLiteral)
            Assert.equal(whole.intValue, 2147483647)
            const bottom = parseDealFile("export function f(): null {\n  let r = -2147483648;\n}\n", "t")
                .functions[0].body[0].value!
            Assert.equal(bottom.intValue, -2147483648)
        }

        test("expressions: a call through a member, and 'await'") {
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = a.name(1);\n}\n"), "a.name(1)")
            Assert.equal(firstBody("export async function f(a: int): null {\n  let r = await a.b();\n}\n"), "(await a.b())")
            // `await` applies to a call and to nothing else — the language's own
            // suite pins `await 42` as a compile-time error.
            refused("async function f(): null {\n  await 42;\n  return null;\n}\n\nexport function g(): null {\n  return null;\n}\n",
                "'await' applies to a call")
        }

        test("expressions: a template carries a parsed expression, not a string") {
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = `n=${a + 1}`;\n}\n"), "`n=${(a + 1)}`")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = `${a}`;\n}\n"), "`${a}`")
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = `plain`;\n}\n"), "`plain`")
            // A template inside a hole: the scanner returns to template mode for
            // the outer one when the inner one closes.
            Assert.equal(firstBody("export function f(a: int): null {\n  let r = `x${`y${a}z`}w`;\n}\n"),
                "`x${`y${a}z`}w`")
            // An empty hole's neighbours are still two segments: `n` holes, `n + 1`.
            const templated = parseDealFile("export function f(a: int): null {\n  let r = `a${a}b${a}c`;\n}\n", "t")
            const value = templated.functions[0].body[0].value!
            Assert.equal(value.texts.length, 3)
            Assert.equal(value.elements.length, 2)
        }

        test("expressions: a function expression is an expression") {
            const statement = parseDealFile(`export function f(a: int): null {
  let g = function (x: int): int {
    return x + 1;
  };
  let h = async function (): null {
  };
}
`, "t").functions[0].body
            const g = statement[0].value!
            Assert.isTrue(g.kind === DealExprKind.Function)
            Assert.isTrue(g.isAsync === false)
            Assert.equal(g.params.length, 1)
            Assert.equal(g.result?.text(), "int")
            Assert.equal(g.body.length, 1)
            Assert.isTrue(statement[1].value!.isAsync)
        }

        test("assignment targets: a name, a field, an element — and nothing else") {
            const statements = parseDealFile(`export function f(t: table): null {
  t.key = 1;
  t[0] = 2;
}
`, "t").functions[0].body
            Assert.isTrue(statements[0].kind === DealStmtKind.Assign)
            Assert.equal(render(statements[0].target), "t.key")
            Assert.equal(render(statements[1].target), "t[0]")
            refused("export function f(a: int): null {\n  a + 1 = 2;\n}\n", "only a name, a field or an element can be assigned")
        }

        test("semicolons: optional at a statement boundary, required anywhere else") {
            // The spec's list: `}` and the keywords that can only begin a statement.
            parseDealFile("export function f(): null {\n  let a: int = 1\n  let b: int = 2;\n}\n", "t")
            parseDealFile("export function f(): null {\n  let a: int = 1\n}\n", "t")
            // A line break is not a boundary: two statements on separate lines
            // without one are still one statement, and that is an error.
            refused("export function f(t: table): null {\n  t.a = 1\n  t.b = 2\n}\n",
                "expected ';' after an assignment")
            refused("export function f(): int {\n  return 1 2;\n}\n", "expected ';' after a 'return'")
        }

        test("a fault is reported where it is, not where the file started") {
            // The position is part of the interface: a model repairing this needs
            // the line, and an off-by-one here sends it to the wrong place.
            const message = refusal(`export function f(x: int): int {
  let a: int = 1;
  let b: int = 2;
  return a +;
}
`)
            Assert.isTrue(message.includes("4:13"),
                `the position should point at the expression: ${message}`)
            Assert.isTrue(message.includes("expected an expression"), message)
        }

        test("comments are nodes, with their positions and their spelling") {
            const file = parseDealFile(`// a line comment
/* a block
   comment */
/** a doc comment */
// @jsonable
export function f(x: int): int {
  return x; // trailing
}
`, "t")
            Assert.equal(file.comments.length, 5)
            Assert.isTrue(file.comments[0].kind === DealCommentKind.Line)
            Assert.equal(file.comments[0].written(), "// a line comment")
            Assert.equal(file.comments[0].line, 1)
            // A block comment's text is verbatim, newlines included, and it knows
            // where it ended.
            Assert.isTrue(file.comments[1].kind === DealCommentKind.Block)
            Assert.equal(file.comments[1].line, 2)
            Assert.equal(file.comments[1].endLine, 3)
            Assert.equal(file.comments[1].written(), "/* a block\n   comment */")
            // `/**` is the spelling a documentation reader looks for.
            Assert.isTrue(file.comments[2].isDoc())
            Assert.isFalse(file.comments[1].isDoc())
            Assert.isFalse(file.comments[0].isDoc())
            // A directive is a comment too, and appears in both lists.
            Assert.equal(file.comments[3].written(), "// @jsonable")
            Assert.equal(file.directives.length, 1)
            Assert.equal(file.directives[0].name, "jsonable")
            Assert.equal(file.comments[4].written(), "// trailing")
        }

        test("a doc comment attaches to the declaration under it, and a blank line detaches it") {
            const file = parseDealFile(`/** The first. */
export function first(): null {
}

/** Not attached: a blank line is between. */

export function second(): null {
}

// one
// two
export function third(): null {
}
`, "t")
            const first = file.leadingComments(file.functions[0].line)
            Assert.equal(first.length, 1)
            Assert.equal(first[0].text, "* The first. ")
            Assert.equal(file.leadingComments(file.functions[1].line).length, 0)
            const third = file.leadingComments(file.functions[2].line)
            Assert.equal(third.length, 2)
            Assert.equal(third[0].text, " one")
            Assert.equal(third[1].text, " two")
        }

        test("a comment is whitespace to the grammar and nothing else") {
            // The two halves of the claim: the parse is unchanged, and the
            // positions of everything after a comment are still their own.
            const file = parseDealFile(`export function /* here */ f(x: int): int {
  // and here
  let y: int = x /* inline */ + 1;
  return y;
}
`, "t")
            Assert.equal(file.functions.length, 1)
            Assert.equal(file.functions[0].name, "f")
            Assert.equal(file.comments.length, 3)

            const positioned = parseDealFile(`/* a block
   over three
   lines */
export function f(): int {
  return 1;
}
`, "t")
            // The block comment covers lines 1–3, so the declaration is on 4 —
            // a multi-line comment must move the line counter and nothing else.
            Assert.equal(positioned.comments[0].endLine, 3)
            Assert.equal(positioned.functions[0].line, 4)
            Assert.equal(positioned.functions[0].body[0].line, 5)

            // A `//` inside a string, and inside a template's text, is data.
            const quoted = parseDealFile("export function f(): string {\n  return \"a // b\";\n}\n", "t")
            Assert.equal(quoted.comments.length, 0)
            const templated = parseDealFile("export function f(): string {\n  return \`a /* b */ c\`;\n}\n", "t")
            Assert.equal(templated.comments.length, 0)

            // A block comment does not nest: the first `*/` ends it.
            const nested = parseDealFile("/* /* */ export function f(): null {\n}\n", "t")
            Assert.equal(nested.comments.length, 1)
            Assert.equal(nested.comments[0].text, " /* ")
        }

        test("a line comment ends at any line terminator") {
            const lf = parseDealFile("// one\nexport function f(): null {\n}\n", "t")
            Assert.equal(lf.comments[0].text, " one")
            const crlf = parseDealFile("// one\r\nexport function f(): null {\r\n}\r\n", "t")
            Assert.equal(crlf.comments[0].text, " one")
            const cr = parseDealFile("// one\rexport function f(): null {\r}\r", "t")
            Assert.equal(cr.comments[0].text, " one")
            Assert.equal(cr.functions.length, 1)
        }

        test("a comment is not a token, and a directive is kept") {
            const file = parseDealFile(`// @jsonable
// a plain comment
/* a block
   comment */
export function f(): null // trailing
{
}
`, "t")
            Assert.equal(file.directives.length, 1)
            Assert.equal(file.directives[0].name, "jsonable")
            Assert.equal(file.functions.length, 1)
        }

        test("CRLF and a lone CR are line terminators too") {
            const file = parseDealFile("export function f(): int {\r\n  return 1;\r\n}\r\nexport function g(): int {\r  return 2;\r}\r", "t")
            Assert.equal(file.functions.length, 2)
            refused("export function f(): int {\r\n  let a: int = 1\r\n  a = 2\r\n}\r\n", "expected ';' after a declaration")
        }

        test("the rules the front end owns beyond the grammar") {
            // Each of these is a rule the language's own corpus pins with an error
            // code, and each is decidable from one file — which is what makes it
            // the front end's rather than a checker's. The codes are the corpus's.

            // `$` is for names the compiler generates: no user declaration may
            // have one, while a *reference* to a generated name is a name.
            refused("function bad(lib$name: int): int {\n  return 1;\n}\nexport function main(): null {\n  return null;\n}\n",
                "a user name may not contain '$'")
            refused("export function f(): null {\n  let x$y: int = 1;\n}\n", "a user name may not contain '$'")
            refused("export function f(x$y: int): null {\n}\n", "a user name may not contain '$'")
            parseDealFile("export function f(x: int): int {\n  return C$fromJson(x);\n}\n", "t")

            // Directives: the recognized names only, matched as prefixes, with the
            // argument rules the spec gives them.
            refused("// @foo bar\nexport function f(): null {\n}\n", "is not a compiler directive")
            refused("// @jsonable unexpected\nexport function f(): null {\n}\n", "'@jsonable' takes no argument")
            refused("// @deal-version\nexport function f(): null {\n}\n", "'@deal-version' needs a version")
            refused("// @deal-version 1.2 1.3\nexport function f(): null {\n}\n", "takes one version")
            refused("// @deal-version 1.1\nexport function f(): null {\n}\n", "is not a version this front end reads")
            refused("// @deal-version 2.0\nexport function f(): null {\n}\n", "is not a version this front end reads")
            refused("export function f(): null {\n}\n// @deal-version 1.2\n", "must come before the first declaration")
            refused("// @deal-version 1.2\n// @deal-version 1.2\nexport function f(): null {\n}\n", "one '@deal-version' at most")
            // A prefix match is a match: `@deal-version1.2` is the directive.
            const versioned = parseDealFile("// @deal-version1.2\nexport function f(): null {\n}\n", "t")
            Assert.equal(versioned.directives.length, 1)
            Assert.equal(versioned.directives[0].name, "deal-version")
            Assert.equal(versioned.directives[0].argument, "1.2")
            // The deal-ui annotations the reference lexer also knows.
            Assert.equal(parseDealFile("// @ui-root\nexport function f(): null {\n}\n", "t").directives.length, 1)

            // `int` is 32-bit, and `-2147483648` is spellable only as itself.
            refused("export function f(): int {\n  return 2147483648;\n}\n", "outside the 32-bit range")
            refused("export function f(): int {\n  return 0 - 2147483648;\n}\n", "outside the 32-bit range")
            refused("export function f(): int {\n  return -2147483649;\n}\n", "outside the 32-bit range")
            refused("export function f(): int {\n  return -(2147483648);\n}\n", "outside the 32-bit range")
            parseDealFile("export function f(): int {\n  return -2147483648;\n}\n", "t")
            parseDealFile("export function f(): int {\n  return 2147483647;\n}\n", "t")

            // A name declared twice in one scope; an inner block may shadow.
            refused("export function f(): null {\n  let x: int = 1;\n  let x: int = 2;\n}\n",
                "is declared twice in the same scope")
            refused("function f(v: int, v: int): int {\n  return v;\n}\n", "is declared twice in the same scope")
            refused("function f(v: int): int {\n  let v: int = 1;\n  return v;\n}\n",
                "is declared twice in the same scope")
            refused("export function f(): null {\n}\nexport function f(): null {\n}\n",
                "is declared twice in the same scope")
            parseDealFile("export function f(x: int): int {\n  if (x > 0) {\n    let x: int = 1;\n    return x;\n  }\n  return x;\n}\n", "t")
        }

        test("the messages a writer gets back name the construct and the fix") {
            refused("export function f(a: int): null {\n  if (a == 1) {\n  }\n}\n",
                "DEAL spells equality '===' — write '==='")
            refused("export function f(a: int): null {\n  if (a != 1) {\n  }\n}\n",
                "DEAL spells equality '===' — write '!=='")
            refused("export function f(a: int): null {\n  for (let v of a) {\n  }\n}\n",
                "a 'for … of' declares the element type")
            refused("export function f(a: int): null {\n  let s: string = \"abc;\n}\n",
                "unterminated string literal")
            refused("export function f(a: int): null {\n  let s: string = `abc;\n}\n",
                "unterminated template literal")
            refused("/* never closed\nexport function f(): null {\n}\n", "unterminated block comment")
            refused("export function from(a: int): null {\n}\n",
                "'from' is a keyword in DEAL and cannot be a name")
            refused("export function f(a: int): null {\n  let x: int = 1;\n}\n}\n",
                "expected 'function', 'class' or 'import' at the top level")
        }

        /**
         * The spec's "Compile-time diagnostic format" requires a stable code, a
         * severity, a file and a span on *every* diagnostic — and the corpus names
         * the code it expects, so a refusal whose code changes class is a change a
         * reader can see. What is pinned here is the class each fault belongs to,
         * one per range the spec defines.
         */
        test("every refusal carries the spec's code, severity, file and span") {
            checkCodes([
                // E1xxx — lexical and parse, one row per production family.
                new CodeRow("export function f(): null {\n  if (a == 1) {\n  }\n}\n", "E1001"),
                new CodeRow("export function f(a: int): null {\n  let s: string = \"abc;\n}\n", "E1003"),
                new CodeRow("/* never closed\nexport function f(): null {\n}\n", "E1004"),
                new CodeRow("export function f(a: int b: int): null {\n}\n", "E1010"),
                new CodeRow("export function f() {\n}\n", "E1011"),
                new CodeRow("export function f(): null {\n  return 5000000000;\n}\n", "E1036"),
                new CodeRow("export function f(): null {\n  has (1);\n}\n", "E1040"),
                new CodeRow("let x: int = 1;\n", "E1049"),
                new CodeRow("import console from \"std/console\";\n", "E1019"),
                new CodeRow("// @not-a-directive\nexport function f(): null {\n}\n", "E1044"),
                new CodeRow("// @deal-version 2.0\nexport function f(): null {\n}\n", "E1046"),
                new CodeRow("export function f(): null {\n  try {\n  }\n}\n", "E1026"),
                // E2xxx — names. E3xxx — types. E4xxx — class shape.
                new CodeRow("export function f(): null {\n  let bad$name: int = 1;\n}\n", "E2008"),
                new CodeRow("export function f(): null {\n  let x: int = 1;\n  let x: int = 2;\n}\n", "E2002"),
                new CodeRow("export function f(a: string | int): null {\n}\n", "E3005"),
                new CodeRow("export async function f(): null {\n  await 42;\n}\n", "E3013"),
                new CodeRow("export class C {}\nexport class D extends C {\n}\n", "E4001"),
            ])
            Assert.isTrue(diagnosticOf("export class C {\n  x: int = 0;\n}\n") === undefined,
                "a valid class is not a diagnostic")
        }

        /**
         * Recovery, which is what a *repair* pass needs: the faults in a file are
         * independent mistakes in independent units, and a parse that stopped at
         * the first one costs a round-trip each. What makes it usable rather than
         * noisy is the unit: a fault abandons its own declaration or statement, so
         * what it would have cascaded into is never parsed and never reported.
         */
        test("a fault does not hide the ones after it, and does not cascade") {
            const source = `export function one(): null {
  let a: int = 5000000000;
  return null;
}

export function two(): null {
  let bad$name: int = 1;
  return null;
}

export function three() {
  return null;
}
`
            const result = parseDealFileCollecting(source, "t")
            // Compared as a whole, so a wrong expectation prints what was found
            // rather than only which index was off.
            let seen = ""
            for (const diagnostic of result.diagnostics) {
                seen += `${diagnostic.errorCode}@${diagnostic.line} `
            }
            Assert.equal(seen.trim(), "E1036@2 E2008@7 E1011@11",
                `diagnostics found: ${seen}`)
            Assert.isTrue(!result.capped, "three faults is well inside the budget")
            // A fault in a *body* abandons the statement, not the declaration: the
            // two declarations that were readable are in the tree.
            Assert.equal(result.file.functions.length, 2)
            // The strict entry point refuses the same source at the same fault.
            const strict = diagnosticOf(source)
            Assert.isTrue(strict !== undefined, "the strict entry point refuses it")
            if (strict !== undefined) {
                Assert.equal(strict.errorCode, "E1036")
            }

            // One fault is one diagnostic: the statements after it are readable, so
            // nothing else is wrong, and nothing else is said.
            Assert.equal(parseDealFileCollecting(
                "export function f(): null {\n  let x: int = ;\n  return null;\n}\n", "t")
                .diagnostics.length, 1)

            // And the budget is a budget: thirty faults are reported as twenty, with
            // the cap said out loud rather than hidden.
            let many = "export function f(): null {\n"
            for (let i = 0; i < 30; i++) {
                many += `  let x${i}: int = ;\n`
            }
            many += "}\n"
            const capped = parseDealFileCollecting(many, "t")
            Assert.equal(capped.diagnostics.length, 20)
            Assert.isTrue(capped.capped, "the cap is reported, not silent")
            // And a fault that is refused carries all of what the spec asks for.
            const found: DealDiagnostic | undefined = diagnosticOf("let x: int = 1;\n")
            Assert.isTrue(found !== undefined, "a top-level let is refused")
            if (found !== undefined) {
                Assert.equal(found.errorCode, "E1049")
                Assert.equal(found.severity, "error")
                Assert.equal(found.file, "t")
                Assert.equal(found.line, 1)
                Assert.isTrue(found.spanLength >= 1, "a span is at least one character")
                Assert.isTrue(found.meaning.length > 0, "the code's meaning is carried")
                Assert.isTrue(found.toText().includes("code: E1049"), found.toText())
            }
        }
    }
}
