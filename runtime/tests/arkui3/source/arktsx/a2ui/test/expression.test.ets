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
/** Expression Engine Tests — ported from GenUI tests. */
import { Assert } from "@koalaui/harness"
import { Lexer, TokenType } from "../lib/expression/lexer"
import { Parser as ExprParser, ExprKind } from "../lib/expression/parser"
import { Catalog } from "../lib/catalog/catalog"
import { Evaluator, Value, EvalResult, VariableResolver } from "../lib/expression/evaluator"
import { ColorMode, SurfaceState } from "../lib/state"
import { Expression } from "../lib/types"

// ───── Test Resolver ──────────────────────────────────────────────

class TestResolver implements VariableResolver {
    private values: Map<string, string | number | boolean>

    constructor() {
        this.values = new Map<string, string | number | boolean>({
            "$__widthBreakpoint": "md",
            "$__colorMode": "light",
            "$__dataModel": "root",
            "$__dataModel.user": "Alice,Bob,Charlie",
            "$__dataModel.color": "blue",
            "$__dataModel.profile.city": "Shenzhen",
            "$__dataModel.emptyList": "",
            "$index": 0,
            "$item": "test",
        })
    }

    resolveVariable(name: string): Value | undefined {
        const raw = this.values.get(name)
        if (raw !== undefined) {
            if (typeof raw === "number") return Value.num(raw as number)
            if (typeof raw === "boolean") return Value.bool(raw as boolean)
            return Value.str(raw as string)
        }
        return undefined
    }

    resolveJsonPointer(path: string): Value | undefined {
        if (path === "/color") return Value.str("blue")
        if (path === "/profile/city") return Value.str("Shenzhen")
        if (path === "/user/1/Age") return Value.str("18")
        if (path === "/profile/tags/0") return Value.str("dev")
        return undefined
    }

    callFunction(name: string, args: Value[]): EvalResult {
        if (name === "size") {
            if (args.length === 0) return EvalResult.fail("size() requires 1 argument")
            if (args.length > 1) return EvalResult.fail("size() takes at most 1 argument")
            return EvalResult.ok(Value.num(3))
        }
        return EvalResult.fail(`Unknown function: ${name}`)
    }
}

// ───── Lexer (port of GenUI expression lexer spec) ────────────────

export function testExpressionLexer(): void {
    // Numbers
    const t1 = new Lexer("42 3.14").tokenize()
    Assert.equal(t1[0].type, TokenType.NUMBER)
    Assert.equal(t1[0].value, 42)
    Assert.equal(t1[1].type, TokenType.NUMBER)
    Assert.equal(t1[1].value, 3.14)

    // Strings (single-quoted per GenUI spec)
    const t2 = new Lexer("'hello'").tokenize()
    Assert.equal(t2[0].type, TokenType.STRING)
    Assert.equal(t2[0].value, "hello")

    // Identifiers with $ prefix
    const t3 = new Lexer("$item foo size").tokenize()
    Assert.equal(t3[0].value, "$item")
    Assert.equal(t3[1].value, "foo")
    Assert.equal(t3[2].value, "size")

    // Operators
    const t4 = new Lexer("1 + 2 * 3 == 4 && true").tokenize()
    Assert.equal(t4[0].type, TokenType.NUMBER)
    Assert.equal(t4[1].type, TokenType.PLUS)
    Assert.equal(t4[3].type, TokenType.STAR)
    Assert.equal(t4[5].type, TokenType.EQ2)

    // Boolean keywords
    const t5 = new Lexer("true false").tokenize()
    Assert.equal(t5[0].type, TokenType.TRUE)
    Assert.equal(t5[1].type, TokenType.FALSE)

    // Comparison operators
    const t6 = new Lexer("a <= b >= c != d").tokenize()
    Assert.equal(t6[1].type, TokenType.LT_EQ)
    Assert.equal(t6[3].type, TokenType.GT_EQ)
    Assert.equal(t6[5].type, TokenType.BANG_EQ)

    // Error: single &, |, =
    const t7 = new Lexer("a & b").tokenize()
    Assert.equal(t7[0].type, TokenType.ERROR)

    const t8 = new Lexer("a | b").tokenize()
    Assert.equal(t8[0].type, TokenType.ERROR)

    const t9 = new Lexer("a = b").tokenize()
    Assert.equal(t9[0].type, TokenType.ERROR)

    // Unterminated string
    const t10 = new Lexer("'hello").tokenize()
    Assert.equal(t10[0].type, TokenType.ERROR)

    console.log("[TEST] Lexer: all tests passed")
}

// ───── Parser ─────────────────────────────────────────────────────

export function testExpressionParser(): void {
    const p = new ExprParser()

    // Arithmetic precedence: 1 + 2 * 3 = (1 + (2 * 3))
    let ast = p.parse("1 + 2 * 3")
    Assert.isDefined(ast)
    Assert.equal(ast!.kind, ExprKind.BINARY)
    Assert.equal(ast!.op, "+")
    Assert.equal(ast!.right!.kind, ExprKind.BINARY)
    Assert.equal(ast!.right!.op, "*")

    // String concatenation
    ast = p.parse("'Hello ' + 'World'")
    Assert.isDefined(ast)
    Assert.equal(ast!.kind, ExprKind.BINARY)

    // Ternary
    ast = p.parse("true ? 'yes' : 'no'")
    Assert.isDefined(ast)
    Assert.equal(ast!.kind, ExprKind.TERNARY)

    // Member access: $__dataModel.user.name
    ast = p.parse("$__dataModel.user.name")
    Assert.isDefined(ast)
    Assert.equal(ast!.kind, ExprKind.MEMBER_ACCESS)

    // Function call
    ast = p.parse("size($__dataModel.user)")
    Assert.isDefined(ast)
    Assert.equal(ast!.kind, ExprKind.FUNC_CALL)
    Assert.isDefined(ast!.callee)
    Assert.equal(ast!.callee!.name, "size")

    // Grouping
    ast = p.parse("(1 + 2) * 3")
    Assert.isDefined(ast)
    Assert.equal(ast!.kind, ExprKind.BINARY)
    Assert.equal(ast!.op, "*")

    // Comparison
    ast = p.parse("10 > 5")
    Assert.isDefined(ast)
    Assert.equal(ast!.op, ">")

    // Boolean logic
    ast = p.parse("true && false || true")
    Assert.isDefined(ast)
    Assert.equal(ast!.kind, ExprKind.BINARY)

    // Nested ternary
    ast = p.parse("false ? 'a' : true ? 'b' : 'c'")
    Assert.isDefined(ast)
    Assert.equal(ast!.kind, ExprKind.TERNARY)

    // Error: incomplete expression
    Assert.isUndefined(p.parse("1 +"))
    Assert.isTrue(p.getError().length > 0)

    // Error: unbalanced parens
    Assert.isUndefined(p.parse("(1 + 2"))

    console.log("[TEST] Parser: all tests passed")
}

// Shared parser + resolver for evaluator tests
const _evalParser: ExprParser = new ExprParser()
const _evalResolver: TestResolver = new TestResolver()

function _eval(exprSrc: string): EvalResult {
    const ast = _evalParser.parse(exprSrc)
    Assert.isDefined(ast)
    return new Evaluator(_evalResolver).evaluate(ast!)
}

// ───── Evaluator (port of GenUI expression eval) ─────────────────

export function testExpressionEvaluator(): void {
    // ── GenUI: {{ 1 + 2 }} → 3 ──
    let result = _eval("1 + 2")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, 3)

    // ── GenUI: {{ 1 + 2 * 3 }} → 7 ──
    result = _eval("1 + 2 * 3")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, 7)

    // ── GenUI: {{ (1 + 2) * 3 }} → 9 ──
    result = _eval("(1 + 2) * 3")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, 9)

    // ── String concatenation ──
    result = _eval("'Hello' + ' ' + 'World'")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Hello World")

    // ── Ternary ──
    result = _eval("10 > 5 ? 'big' : 'small'")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "big")

    result = _eval("5 > 10 ? 'big' : 'small'")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "small")

    // ── Boolean logic ──
    result = _eval("true && false")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, false)

    result = _eval("true && true")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, true)

    result = _eval("false || true")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, true)

    // ── Unary NOT ──
    result = _eval("!true")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, false)

    result = _eval("!false")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, true)

    // ── Unary minus ──
    result = _eval("-5")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, -5)

    // ── Comparison ──
    result = _eval("10 == 10")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, true)

    result = _eval("'abc' != 'def'")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, true)

    result = _eval("5 > 3")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, true)

    // ── Modulo ──
    result = _eval("10 % 3")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, 1)

    // ── Short-circuit ──
    result = _eval("false && true")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, false)

    result = _eval("true || false")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, true)

    // ── Division by zero → error ──
    result = _eval("10 / 0")
    Assert.isFalse(result.success)

    result = _eval("10 % 0")
    Assert.isFalse(result.success)

    // ── String + number coerce ──
    result = _eval("'Score: ' + 95")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Score: 95")

    // ── Bool + string coerce ──
    result = _eval("true + ''")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "true")

    // ── null value support ──
    result = _eval("null")
    Assert.isTrue(result.success)
    Assert.isTrue(result.value!.isNull())

    // null == null → true
    result = _eval("null == null")
    Assert.isTrue(result.success)

    // null != 0 → true (string comparison)
    result = _eval("null != 0")
    Assert.isTrue(result.success)

    // null + 1 → null
    result = _eval("null + 1")
    Assert.isTrue(result.success)

    // !null → true (null is falsy)
    result = _eval("!null")
    Assert.isTrue(result.success)
    Assert.isTrue(result.value!.value as boolean)

    // ── GroupedExpression — parenthesis wraps inner expression ──
    result = _eval("(1 + 2)")
    Assert.isTrue(result.success, "Grouped expression should succeed")
    Assert.equal(result.value!.value, 3, "(1 + 2) = 3")

    // Grouping with priority: (1 + 2) * 3 = 9
    result = _eval("(1 + 2) * 3")
    Assert.isTrue(result.success, "Grouped arithmetic should succeed")
    Assert.equal(result.value!.value, 9, "(1 + 2) * 3 = 9")

    // Nested grouping
    result = _eval("((1 + 2) * 3)")
    Assert.isTrue(result.success, "Nested grouped expression")
    Assert.equal(result.value!.value, 9, "((1 + 2) * 3) = 9")

    // Template literals (backtick strings)
    result = _eval("`Hello World`")
    Assert.isTrue(result.success, "Template literal should succeed")
    Assert.equal(result.value!.value, "Hello World", "Backtick string value")

    // ── GenUI: `${/color}` JSON pointer ──
    result = _eval("'Color = ' + ${/color}")
    Assert.isTrue(result.success, "JSON pointer in concat should succeed")

    // ── GenUI: `${/profile/city}` — nested JSON pointer ──
    result = _eval("'City = ' + ${/profile/city}")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "City = Shenzhen")

    // ── GenUI: `$__dataModel.color` — direct field access via path ──
    result = _eval("'Color = ' + $__dataModel.color")
    Assert.isTrue(result.success)

    console.log("[TEST] Evaluator: all tests passed")
}

// ───── Missing Fields and Type Conversion Tests ───────────────────

export function testMissingFieldsAndTypeConversion(): void {
    // Missing field in comparison: should degrade gracefully to "" → 0
    let result = _eval("$__dataModel.nonexistent > 0")
    Assert.isTrue(result.success, "Missing field in comparison should succeed")
    Assert.equal(result.value!.value, false, "empty string → 0, 0 > 0 = false")

    // Missing field less than comparison
    result = _eval("$__dataModel.nonexistent < 5")
    Assert.isTrue(result.success, "Missing field in < comparison")
    Assert.equal(result.value!.value, true, "empty string → 0, 0 < 5 = true")

    // Missing field in arithmetic: should concatenate as string
    result = _eval("$__dataModel.nonexistent + 1")
    Assert.isTrue(result.success, "Missing field in + should succeed")
    Assert.equal(result.value!.value, "1", "empty string + number = string concatenation")

    // Missing field in subtraction: "" → 0
    result = _eval("$__dataModel.nonexistent - 1")
    Assert.isTrue(result.success, "Missing field in - should succeed")
    Assert.equal(result.value!.value, -1, "empty string → 0, 0 - 1 = -1")

    // Missing field in ternary
    result = _eval("$__dataModel.nonexistent > 0 ? 'yes' : 'no'")
    Assert.isTrue(result.success, "Missing field in ternary should succeed")
    Assert.equal(result.value!.value, "no", "empty string → 0, 0 > 0 = false → 'no'")

    // String to number: non-numeric string → 0
    result = _eval("'abc' > 5")
    Assert.isTrue(result.success, "String > number comparison")
    Assert.equal(result.value!.value, false, "'abc' → 0, 0 > 5 = false")

    // String to number: numeric string converts properly
    result = _eval("'3' * 2")
    Assert.isTrue(result.success, "Numeric string multiplication")
    Assert.equal(result.value!.value, 6, "'3' → 3, 3 * 2 = 6")

    // String subtraction
    result = _eval("'hello' - 1")
    Assert.isTrue(result.success, "Non-numeric string subtraction")
    Assert.equal(result.value!.value, -1, "'hello' → 0, 0 - 1 = -1")

    // Boolean logic with string: !'hello' → false (non-empty string is truthy)
    result = _eval("!'hello'")
    Assert.isTrue(result.success, "NOT of non-empty string")
    Assert.equal(result.value!.value, false, "non-empty string is truthy, !truthy = false")

    // Boolean logic with empty string: !'' → true (empty string is falsy)
    result = _eval("!''")
    Assert.isTrue(result.success, "NOT of empty string")
    Assert.equal(result.value!.value, true, "empty string is falsy, !falsy = true")

    // Short-circuit: right side of && should not be evaluated
    result = _eval("false && 10 / 0")
    Assert.isTrue(result.success, "Short-circuit && should not evaluate right side")
    Assert.equal(result.value!.value, false, "false && anything = false")

    // Short-circuit: right side of || should not be evaluated
    result = _eval("true || 10 / 0")
    Assert.isTrue(result.success, "Short-circuit || should not evaluate right side")
    Assert.equal(result.value!.value, true, "true || anything = true")

    // null in numeric comparison
    result = _eval("null > 0")
    Assert.isTrue(result.success, "null > number comparison")
    Assert.equal(result.value!.value, false, "null is treated as falsy/0")

    result = _eval("null < 5")
    Assert.isTrue(result.success, "null < number comparison")
    Assert.equal(result.value!.value, false, "null is treated as falsy/0")

    // null + number result
    result = _eval("null + 1")
    Assert.isTrue(result.success, "null + number")
    Assert.isTrue(result.value!.isNull(), "null + number = null")

    console.log("[TEST] Missing fields and type conversion passed")
}

// ───── GenUI: $__colorMode (e2e_color_mode_valid/invalid.json) ──

export function testGenuiColorMode(): void {
    // Valid: direct access
    let result = _eval("'Color mode = ' + $__colorMode")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Color mode = light")

    // Valid: ternary branch on $__colorMode
    result = _eval("$__colorMode == 'light' ? 'Theme branch = light' : 'Theme branch = dark'")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Theme branch = light")

    // Invalid: wrong case $__ColorMode → fail (graceful)
    result = _eval("'Wrong case = ' + $__ColorMode")
    Assert.isFalse(result.success)

    // Invalid: member access on string
    result = _eval("'Invalid = ' + $__colorMode.value")
    Assert.isFalse(result.success)

    const state = new SurfaceState()
    const mode = new Expression("{{ $__colorMode }}", "$__colorMode")
    Assert.equal(state.resolveExpression(mode), "light")
    state.setColorMode(ColorMode.Dark)
    Assert.equal(state.resolveExpression(mode), "dark")

    console.log("[TEST] GenUI: $__colorMode passed")
}

// ───── GenUI: $__widthBreakpoint (e2e_width_breakpoint_valid/invalid.json) ──

export function testGenuiWidthBreakpoint(): void {
    // Valid: direct access
    let result = _eval("'Breakpoint = ' + $__widthBreakpoint")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Breakpoint = md")

    // Valid: conditional
    result = _eval("$__widthBreakpoint == 'sm' ? 'Breakpoint branch = sm' : 'Breakpoint branch != sm'")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Breakpoint branch != sm")

    // Invalid: typo
    result = _eval("'Typo = ' + $__widthBreakPoint")
    Assert.isFalse(result.success)

    // Invalid: underscores
    result = _eval("'Alias = ' + $__width_breakpoint")
    Assert.isFalse(result.success)

    // Invalid: member access on string
    result = _eval("'Invalid = ' + $__widthBreakpoint.value")
    Assert.isFalse(result.success)

    console.log("[TEST] GenUI: $__widthBreakpoint passed")
}

// ───── GenUI: $__dataModel (e2e_data_model_valid/invalid.json) ──

export function testGenuiDataModel(): void {
    // Valid: field access
    let result = _eval("'Color = ' + $__dataModel.color")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Color = blue")

    // Valid: nested field access
    result = _eval("'City = ' + $__dataModel.profile.city")
    Assert.isTrue(result.success)

    // Missing field in concatenation: graceful degradation to empty string
    result = _eval("'Missing = ' + $__dataModel.nonexistent")
    Assert.isTrue(result.success, "Missing field should degrade gracefully")
    Assert.equal(result.value!.value, "Missing = ", "Missing field becomes empty string")

    // Invalid: wrong root name
    result = _eval("'Wrong = ' + $__dataModelMissing.x")
    Assert.isFalse(result.success)

    console.log("[TEST] GenUI: $__dataModel passed")
}

// ───── GenUI: size() function (e2e_size_valid/invalid.json) ─────

export function testGenuiSizeFunction(): void {
    // Valid: size($__dataModel.user)
    let result = _eval("'User count = ' + size($__dataModel.user)")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "User count = 3")

    // Valid: size($__dataModel.emptyList)
    result = _eval("'Empty list count = ' + size($__dataModel.emptyList)")
    Assert.isTrue(result.success)

    // Invalid: size() with no args
    result = _eval("size()")
    Assert.isFalse(result.success)

    console.log("[TEST] GenUI: size() function passed")
}

// ───── GenUI: combined smoke test (e2e_color_mode.json umbrella) ──

export function testGenuiComprehensiveSmoke(): void {
    const cases: [string, boolean, string][] = [
        // [expression, expectSuccess, expectedValue?]
        ["'Breakpoint = ' + $__widthBreakpoint", true, "Breakpoint = md"],
        ["'Color mode = ' + $__colorMode", true, "Color mode = light"],
        ["'User count = ' + size($__dataModel.user)", true, "User count = 3"],
        ["$__colorMode == 'light' ? 'Theme branch = light' : 'Theme branch = dark'", true, "Theme branch = light"],
        ["'Color mode copy = ' + $__colorMode", true, "Color mode copy = light"],
        ["$__widthBreakpoint == 'sm' ? 'sm' : 'not sm'", true, "not sm"],
        ["'City = ' + $__dataModel.profile.city", true, "City = Shenzhen"],
        ["'Typo = ' + $__colorModes", false, ""],
        ["'Wrong case = ' + $__ColorMode", false, ""],
        ["'Typo = ' + $__widthBreakPoint", false, ""],
        ["'Missing = ' + $__dataModel.nonexistent", true, "Missing = "],
        ["'Wrong = ' + $__dataModelMissing.x", false, ""],
    ]

    for (let i = 0; i < cases.length; i++) {
        const expr = cases[i][0]
        const expectSuccess = cases[i][1]
        const expectedVal = cases[i][2]

        const result = _eval(expr)

        if (expectSuccess) {
            Assert.isTrue(result.success, `Expected success: ${expr}`)
            if (expectedVal.length > 0) {
                Assert.equal(result.value!.value, expectedVal, `Expected ${expectedVal}: ${expr}`)
            }
        } else {
            Assert.isFalse(result.success, `Expected failure: ${expr}`)
        }
    }

    console.log("[TEST] GenUI: comprehensive smoke passed")
}

// ───── GenUI: JSON pointer path expressions ──────────────────────

export function testGenuiJsonPointers(): void {
    let result = _eval("'Color = ' + ${/color}")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Color = blue")

    result = _eval("'City = ' + ${/profile/city}")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "City = Shenzhen")

    result = _eval("'Age = ' + ${/user/1/Age}")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Age = 18")

    // Missing JSON pointer path: graceful degradation to empty string
    result = _eval("'Missing = ' + ${/unknown}")
    Assert.isTrue(result.success, "Missing JSON pointer should degrade gracefully")
    Assert.equal(result.value!.value, "Missing = ", "Missing path becomes empty string")

    console.log("[TEST] GenUI: JSON pointer expressions passed")
}

// ───── GenUI: DataModel access patterns ─────────────────────────

export function testGenuiDataModelAccess(): void {
    let result = _eval("'Color = ' + $__dataModel.color")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Color = blue")

    result = _eval("'City = ' + $__dataModel.profile.city")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "City = Shenzhen")

    result = _eval("$__unknownVar")
    Assert.isFalse(result.success)

    console.log("[TEST] GenUI: DataModel access patterns passed")
}

// ───── Template Literals ────────────────────────────────────────

export function testTemplateLiterals(): void {
    let result = _eval("\`Hello World\`")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, "Hello World")

    console.log("[TEST] Template literals passed")
}

// ───── Grouped Expressions ──────────────────────────────────────

export function testGroupedExpressions(): void {
    let result = _eval("(1 + 2)")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, 3)

    result = _eval("(1 + 2) * 3")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, 9)

    result = _eval("1 + 2 * 3")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, 7)

    result = _eval("((1 + 2) * 3)")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, 9)

    result = _eval("((1 + 2) * (3 + 4))")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, 21)

    result = _eval("(1 + ((2 + 3) * 4))")
    Assert.isTrue(result.success)
    Assert.equal(result.value!.value, 21)

    console.log("[TEST] Grouped expressions passed")
}

// ───── Entry point ────────────────────────────────────────────────

function testCatalogPayload(): void {
    const standard = Catalog.basic()
    const extended = Catalog.extended()
    Assert.equal(standard.toJson().tryGetElement("type")!.asString(), "standard")
    Assert.equal(extended.toJson().tryGetElement("type")!.asString(), "extended")
}

export function main(): void {
    testCatalogPayload()
    testExpressionLexer()
    testExpressionParser()
    testExpressionEvaluator()
    testMissingFieldsAndTypeConversion()
    testGenuiColorMode()
    testGenuiWidthBreakpoint()
    testGenuiDataModel()
    testGenuiSizeFunction()
    testGenuiComprehensiveSmoke()
    testGenuiJsonPointers()
    testGenuiDataModelAccess()
    testTemplateLiterals()
    testGroupedExpressions()
    console.log("[TEST] All expression tests completed successfully")
}
