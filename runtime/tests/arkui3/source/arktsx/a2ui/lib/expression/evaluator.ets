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

import { Expr, ExprKind } from "./parser"

export enum ValueKind {
    NumberValue = "number",
    StringValue = "string",
    BooleanValue = "boolean",
    StringList = "stringlist",
    Null = "null",
}

/**
 * Tagged runtime value from expression evaluation.
 * Supports number, string, boolean, and null types.
 */
export class Value {
    readonly value: number | string | boolean | string[]
    readonly type: ValueKind

    constructor(value: number | string | boolean | string[], type: ValueKind) {
        this.value = value
        this.type = type
    }

    static num(v: number): Value { return new Value(v, ValueKind.NumberValue) }
    static str(v: string): Value { return new Value(v, ValueKind.StringValue) }
    static strList(v: string[]): Value { return new Value(v, ValueKind.StringList) }
    static bool(v: boolean): Value { return new Value(v, ValueKind.BooleanValue) }
    static nullVal(): Value { return new Value(true, ValueKind.Null) }

    isNull(): boolean {
        return this.type === ValueKind.Null
    }

    isString(): boolean {
        return this.type === ValueKind.StringValue
    }

    isStringList(): boolean {
        return this.type === ValueKind.StringList
    }

    isNumber(): boolean {
        return this.type === ValueKind.NumberValue
    }

    isBool(): boolean {
        return this.type === ValueKind.BooleanValue
    }

    toString(): string {
        if (this.isNull()) return "null"
        if (this.isNumber()) {
            const n = this.value as number
            if (n === Math.floor(n) && !Number.isNaN(n) && Number.isFinite(n)) {
                return n.toInt().toString()
            }
            return n.toString()
        }
        if (this.isBool()) {
            return (this.value as boolean) ? "true" : "false"
        }
        if (this.isStringList()) {
            return (this.value as string[]).join()
        }
        return this.value as string
    }

    toNumber(): number {
        if (this.isNull()) return 0
        if (this.isNumber()) return this.value as number
        if (this.isBool()) return (this.value as boolean) ? 1 : 0
        if (this.isStringList()) return NaN
        const parsed = Number.parseFloat(this.value as string)
        return Number.isNaN(parsed) ? 0 : parsed
    }

    toBoolean(): boolean {
        if (this.isNull()) return false
        if (this.isBool()) return this.value as boolean
        if (this.isNumber()) {
            const n = this.value as number
            return n !== 0 && !Number.isNaN(n)
        }
        if (this.isStringList()) {
            return (this.value as string[]).length > 0
        }
        return (this.value as string).length > 0
    }
}

/** Result of expression evaluation — errors reflected via success=false. */
export class EvalResult {
    readonly success: boolean
    readonly value?: Value
    readonly error?: string

    private constructor(success: boolean, value?: Value, error?: string) {
        this.success = success
        this.value = value
        this.error = error
    }

    static ok(value: Value): EvalResult {
        return new EvalResult(true, value)
    }

    static fail(error: string): EvalResult {
        return new EvalResult(false, undefined, error)
    }
}

/** Resolves $variable names during expression evaluation. */
export interface VariableResolver {
    resolveVariable(name: string): Value | undefined
    resolveJsonPointer(path: string): Value | undefined
    callFunction(name: string, args: Value[]): EvalResult
}

/** Evaluator for A2UI {{ }} expression AST. */
export class Evaluator {
    private resolver: VariableResolver
    private maxDepth: int = 200
    private depth: int = 0

    constructor(resolver: VariableResolver) {
        this.resolver = resolver
    }

    evaluate(expr: Expr): EvalResult {
        this.depth = 0
        return this.evalNode(expr)
    }

    private evalNode(expr: Expr): EvalResult {
        this.depth++
        if (this.depth > this.maxDepth) {
            return EvalResult.fail("Expression exceeds maximum evaluation depth")
        }

        let result: EvalResult

        switch (expr.kind) {
            case ExprKind.LITERAL:
                result = this.evalLiteral(expr)
                break
            case ExprKind.VARIABLE:
                result = this.evalVariable(expr)
                break
            case ExprKind.BINARY:
                result = this.evalBinary(expr)
                break
            case ExprKind.UNARY:
                result = this.evalUnary(expr)
                break
            case ExprKind.TERNARY:
                result = this.evalTernary(expr)
                break
            case ExprKind.MEMBER_ACCESS:
                result = this.evalMemberAccess(expr)
                break
            case ExprKind.INDEX_ACCESS:
                result = this.evalIndexAccess(expr)
                break
            case ExprKind.FUNC_CALL:
                result = this.evalFuncCall(expr)
                break
            case ExprKind.GROUPED:
                result = this.evalNode(expr.groupedExpr!)
                break
            case ExprKind.TEMPLATE_LITERAL:
                result = this.evalTemplateLiteral(expr)
                break
            default:
                result = EvalResult.fail(`Unknown expression kind: ${expr.kind}`)
        }

        this.depth--
        return result
    }

    private evalLiteral(expr: Expr): EvalResult {
        const raw = expr.value
        if (raw === undefined) {
            // undefined value represents the null literal
            return EvalResult.ok(Value.nullVal())
        }
        if (typeof raw === "number") {
            return EvalResult.ok(Value.num(raw as number))
        }
        if (typeof raw === "boolean") {
            return EvalResult.ok(Value.bool(raw as boolean))
        }
        return EvalResult.ok(Value.str(raw as string))
    }

    private evalVariable(expr: Expr): EvalResult {
        const name = expr.name
        if (name === undefined) {
            return EvalResult.fail("Variable with no name")
        }

        // Check for JSON Pointer syntax: ${/path}
        if (name.startsWith("$") && name.length > 1 && name[1] === '{') {
            const path = name.substring(2, name.length - 1)
            if (!path.startsWith("/")) {
                return EvalResult.fail(`Invalid JSON Pointer syntax: ${name}`)
            }
            const val = this.resolver.resolveJsonPointer(path)
            if (val === undefined) {
                // Missing JSON pointer path → empty string (per ErrorCode 3204 handling)
                return EvalResult.ok(Value.str(""))
            }
            return EvalResult.ok(val)
        }

        // Allow non-$ identifiers (constants, bare variable names)
        if (!name.startsWith("$")) {
            // Try resolving as a variable anyway
            const val = this.resolver.resolveVariable(name)
            if (val !== undefined) return EvalResult.ok(val)
            return EvalResult.fail(`Unknown identifier: ${name}`)
        }

        const val = this.resolver.resolveVariable(name)
        if (val === undefined) {
            return EvalResult.fail(`no global variables: ${name}`)
        }
        return EvalResult.ok(val)
    }

    // ─── Schema-compliant type coercion helpers ────────────────

    /**
     * Try to convert a Value to a number for arithmetic.
     * Returns the number, or signals failure by returning undefined.
     * Per spec: boolean→number, string→parseFloat, non-numeric strings → 0, failure → undefined.
     */
    private tryToNumber(v: Value): number | undefined {
        if (v.isNull()) return undefined
        if (v.isNumber()) return v.value as number
        if (v.isBool()) return (v.value as boolean) ? 1 : 0
        // String → attempt parse
        const str = v.value as string
        const parsed = Number.parseFloat(str)
        // Non-numeric strings (including empty string) convert to 0 (per spec)
        if (Number.isNaN(parsed)) return 0
        return parsed
    }

    /**
     * Per spec arithmetic coercion: both operands to number.
     * If either conversion fails, return "" (empty string).
     */
    private evalArithmetic(lv: Value, rv: Value, op: (a: number, b: number) => number): EvalResult {
        if (lv.isNull() || rv.isNull()) return EvalResult.ok(Value.nullVal())
        const ln = this.tryToNumber(lv)
        const rn = this.tryToNumber(rv)
        if (ln === undefined || rn === undefined) {
            return EvalResult.ok(Value.str(""))
        }
        const r = op(ln, rn)
        if (!Number.isFinite(r)) return EvalResult.fail("Arithmetic produced non-finite value")
        return EvalResult.ok(Value.num(r))
    }

    /**
     * Per spec < comparison.
     * Same-type strings → dictionary order.
     * Otherwise → convert to number; either fails → returns "".
     */
    private evalLt(lv: Value, rv: Value): EvalResult {
        if (lv.isNull() || rv.isNull()) {
            return EvalResult.ok(Value.bool(false))
        }
        if (lv.isString() && rv.isString()) {
            const lstr = lv.value as string
            const rstr = rv.value as string
            return EvalResult.ok(Value.bool(lstr < rstr))
        }
        const ln = this.tryToNumber(lv)
        const rn = this.tryToNumber(rv)
        if (ln === undefined || rn === undefined) return EvalResult.ok(Value.str(""))
        return EvalResult.ok(Value.bool(ln < rn))
    }

    /**
     * Per spec > comparison.
     */
    private evalGt(lv: Value, rv: Value): EvalResult {
        if (lv.isNull() || rv.isNull()) {
            return EvalResult.ok(Value.bool(false))
        }
        if (lv.isString() && rv.isString()) {
            const lstr = lv.value as string
            const rstr = rv.value as string
            return EvalResult.ok(Value.bool(lstr > rstr))
        }
        const ln = this.tryToNumber(lv)
        const rn = this.tryToNumber(rv)
        if (ln === undefined || rn === undefined) return EvalResult.ok(Value.str(""))
        return EvalResult.ok(Value.bool(ln > rn))
    }

    /**
     * Per spec <= comparison.
     */
    private evalLe(lv: Value, rv: Value): EvalResult {
        if (lv.isNull() || rv.isNull()) {
            const bothNull = lv.isNull() && rv.isNull()
            return EvalResult.ok(Value.bool(bothNull))
        }
        if (lv.isString() && rv.isString()) {
            const lstr = lv.value as string
            const rstr = rv.value as string
            return EvalResult.ok(Value.bool(lstr <= rstr))
        }
        const ln = this.tryToNumber(lv)
        const rn = this.tryToNumber(rv)
        if (ln === undefined || rn === undefined) return EvalResult.ok(Value.str(""))
        return EvalResult.ok(Value.bool(ln <= rn))
    }

    /**
     * Per spec >= comparison.
     */
    private evalGe(lv: Value, rv: Value): EvalResult {
        if (lv.isNull() || rv.isNull()) {
            const bothNull = lv.isNull() && rv.isNull()
            return EvalResult.ok(Value.bool(bothNull))
        }
        if (lv.isString() && rv.isString()) {
            const lstr = lv.value as string
            const rstr = rv.value as string
            return EvalResult.ok(Value.bool(lstr >= rstr))
        }
        const ln = this.tryToNumber(lv)
        const rn = this.tryToNumber(rv)
        if (ln === undefined || rn === undefined) return EvalResult.ok(Value.str(""))
        return EvalResult.ok(Value.bool(ln >= rn))
    }

    // ─── Binary operators ──────────────────────────────────────

    private evalBinary(expr: Expr): EvalResult {
        const left = this.evalNode(expr.left!)
        if (!left.success) return left

        // Short-circuit evaluation for && and ||
        if (expr.op === "&&") {
            if (!left.value!.toBoolean()) {
                return left  // Return left side without evaluating right
            }
            const right = this.evalNode(expr.right!)
            if (!right.success) return right
            return this.evalLogicalAnd(left.value!, right.value!)
        }
        if (expr.op === "||") {
            if (left.value!.toBoolean()) {
                return left  // Return left side without evaluating right
            }
            const right = this.evalNode(expr.right!)
            if (!right.success) return right
            return this.evalLogicalOr(left.value!, right.value!)
        }

        const right = this.evalNode(expr.right!)
        if (!right.success) return right

        const lv = left.value!
        const rv = right.value!

        switch (expr.op) {
            case "+": return this.evalAdd(lv, rv)
            case "-": return this.evalArithmetic(lv, rv, (a, b) => a - b)
            case "*": return this.evalArithmetic(lv, rv, (a, b) => a * b)
            case "/": {
                if (lv.isNull() || rv.isNull()) return EvalResult.ok(Value.nullVal())
                const rn = this.tryToNumber(rv)
                if (rn !== undefined && rn === 0) return EvalResult.fail("Division by zero")
                return this.evalArithmetic(lv, rv, (a, b) => a / b)
            }
            case "%": {
                if (lv.isNull() || rv.isNull()) return EvalResult.ok(Value.nullVal())
                const rn = this.tryToNumber(rv)
                if (rn !== undefined && rn === 0) return EvalResult.fail("Division by zero")
                return this.evalArithmetic(lv, rv, (a, b) => a % b)
            }
            case "==": return this.evalEq(lv, rv)
            case "!=": return this.evalNeq(lv, rv)
            case "<":  return this.evalLt(lv, rv)
            case ">":  return this.evalGt(lv, rv)
            case "<=": return this.evalLe(lv, rv)
            case ">=": return this.evalGe(lv, rv)
            default:
                return EvalResult.fail(`Unknown operator: ${expr.op}`)
        }
    }

    /**
     * Per spec addition + rules.
     * If either operand is string → string concatenation (convert the other to string).
     * Otherwise → arithmetic addition (boolean converts to number).
     */
    private evalAdd(left: Value, right: Value): EvalResult {
        if (left.isNull() || right.isNull()) return EvalResult.ok(Value.nullVal())
        if (left.isString() || right.isString()) {
            return EvalResult.ok(Value.str(left.toString() + right.toString()))
        }
        return EvalResult.ok(Value.num(left.toNumber() + right.toNumber()))
    }

    /**
     * Per spec equality == rules.
     * Same type: direct comparison.
     * Different types: boolean→number or boolean→string, string→number attempt.
     * Conversion failure: returns false.
     */
    private evalEq(lv: Value, rv: Value): EvalResult {
        if (lv.type === rv.type) {
            // Same type: direct comparison
            if (lv.isNull()) return EvalResult.ok(Value.bool(true))
            return EvalResult.ok(Value.bool(lv.toString() === rv.toString()))
        }
        // Different types
        // boolean → number: true=1, false=0
        if (lv.isBool() && rv.isNumber()) {
            return EvalResult.ok(Value.bool(lv.toNumber() === rv.toNumber()))
        }
        if (lv.isNumber() && rv.isBool()) {
            return EvalResult.ok(Value.bool(lv.toNumber() === rv.toNumber()))
        }
        // boolean → string
        if (lv.isBool() && rv.isString()) {
            return EvalResult.ok(Value.bool(lv.toString() === rv.toString()))
        }
        if (lv.isString() && rv.isBool()) {
            return EvalResult.ok(Value.bool(lv.toString() === rv.toString()))
        }
        // string(numeric) → number
        if (lv.isString() && rv.isNumber()) {
            const n = this.tryToNumber(lv)
            if (n === undefined) return EvalResult.ok(Value.bool(false))
            return EvalResult.ok(Value.bool(n === rv.toNumber()))
        }
        if (lv.isNumber() && rv.isString()) {
            const n = this.tryToNumber(rv)
            if (n === undefined) return EvalResult.ok(Value.bool(false))
            return EvalResult.ok(Value.bool(lv.toNumber() === n))
        }
        // Fallback — different incompatible types
        return EvalResult.ok(Value.bool(lv.toString() === rv.toString()))
    }

    /**
     * Per spec inequality != rules.
     * Same logic as == but negated.
     */
    private evalNeq(lv: Value, rv: Value): EvalResult {
        const eq = this.evalEq(lv, rv)
        if (!eq.success) return eq
        return EvalResult.ok(Value.bool(!(eq.value as Value).toBoolean()))
    }

    private evalLogicalAnd(left: Value, right: Value): EvalResult {
        if (!left.toBoolean()) {
            return EvalResult.ok(left)
        }
        return EvalResult.ok(right)
    }

    private evalLogicalOr(left: Value, right: Value): EvalResult {
        if (left.toBoolean()) {
            return EvalResult.ok(left)
        }
        return EvalResult.ok(right)
    }

    private evalUnary(expr: Expr): EvalResult {
        const operand = this.evalNode(expr.left!)
        if (!operand.success) return operand

        switch (expr.op) {
            case "-":
                if (operand.value!.isNull()) return EvalResult.ok(Value.nullVal())
                return EvalResult.ok(Value.num(-operand.value!.toNumber()))
            case "!":
                return EvalResult.ok(Value.bool(!operand.value!.toBoolean()))
            default:
                return EvalResult.fail(`Unknown unary operator: ${expr.op}`)
        }
    }

    private evalTernary(expr: Expr): EvalResult {
        const cond = this.evalNode(expr.cond!)
        if (!cond.success) return cond

        if (cond.value!.toBoolean()) {
            return this.evalNode(expr.thenExpr!)
        } else {
            return this.evalNode(expr.elseExpr!)
        }
    }

    private evalMemberAccess(expr: Expr): EvalResult {
        // Handle .length on strings
        if (expr.name === "length") {
            const objResult = this.evalNode(expr.obj!)
            if (objResult.success && objResult.value !== undefined) {
                const val = objResult.value!
                if (val.isNull()) return EvalResult.ok(Value.num(0))
                if (val.isString()) {
                    return EvalResult.ok(Value.num((val.value as string).length.toDouble()))
                }
                const path = this.buildDottedPath(expr.obj!)
                if (path !== undefined) {
                    const len = this.resolver.callFunction("size", [val])
                    if (len.success) return len
                }
                return EvalResult.ok(Value.num(0))
            }
        }

        // Handle $__dataModel.arr[$index].prop chains through INDEX_ACCESS
        if (expr.obj!.kind === ExprKind.INDEX_ACCESS) {
            const idxObj = expr.obj!
            const idxResult = this.evalNode(idxObj.index!)
            if (idxResult.success && idxResult.value !== undefined && idxResult.value!.isNumber()) {
                const idx = idxResult.value!.toNumber().toInt()
                const objPath = this.buildDottedPath(idxObj.obj!)
                if (objPath !== undefined) {
                    let dataPath = objPath
                    if (dataPath.startsWith("$__dataModel")) {
                        dataPath = dataPath.substring("$__dataModel".length)
                    }
                    dataPath = dataPath.split(".").join("/")
                    dataPath = dataPath + "/" + idx.toString() + "/" + expr.name!
                    if (!dataPath.startsWith("/")) dataPath = "/" + dataPath
                    const val = this.resolver.resolveJsonPointer(dataPath)
                    if (val !== undefined) return EvalResult.ok(val)
                }
            }
        }

        const path = this.buildDottedPath(expr)
        if (path !== undefined) {
            const val = this.resolver.resolveVariable(path)
            if (val !== undefined) return EvalResult.ok(val)
            // For $__dataModel properties, return empty string when not found (per ErrorCode 3204 handling)
            if (path.startsWith("$__dataModel.")) {
                return EvalResult.ok(Value.str(""))
            }
        }
        const obj = this.evalNode(expr.obj!)
        if (!obj.success) return obj
        const name = expr.name!
        if (obj.value!.isNull()) {
            // Accessing property on null returns empty string (per ErrorCode 3204 handling)
            return EvalResult.ok(Value.str(""))
        }
        if (obj.value!.isString()) {
            return EvalResult.fail(`path not found: ${obj.value!.value}.${name}`)
        }
        return EvalResult.fail(`Cannot access property '${name}'`)
    }

    /**
     * Build a dotted path string from an expression AST.
     * Supports chains like $__dataModel.arr, and also handles
     * INDEX_ACCESS with literal numeric indexes: $__dataModel.arr[0].
     */
    private buildDottedPath(expr: Expr): string | undefined {
        if (expr.kind === ExprKind.VARIABLE) {
            return expr.name!
        }
        if (expr.kind === ExprKind.MEMBER_ACCESS) {
            const base = this.buildDottedPath(expr.obj!)
            if (base === undefined) return undefined
            return base + "." + expr.name!
        }
        // Handle $__dataModel.arr[0] — literal numeric indexes
        if (expr.kind === ExprKind.INDEX_ACCESS && expr.index !== undefined) {
            const idxVal = this.evalNode(expr.index!)
            if (idxVal.success && idxVal.value !== undefined && idxVal.value!.isNumber()) {
                const base = this.buildDottedPath(expr.obj!)
                if (base === undefined) return undefined
                return base + "[" + idxVal.value!.toNumber().toInt().toString() + "]"
            }
        }
        return undefined
    }

    private evalIndexAccess(expr: Expr): EvalResult {
        const index = this.evalNode(expr.index!)
        if (!index.success) return index
        const idx = index.value!.toNumber().toInt()

        const path = this.buildDottedPath(expr.obj!)
        if (path !== undefined) {
            let dataPath = path
            if (dataPath.startsWith("$__dataModel")) {
                dataPath = dataPath.substring("$__dataModel".length)
            }
            dataPath = dataPath.split(".").join("/")
            dataPath = dataPath + "/" + idx.toString()
            if (!dataPath.startsWith("/")) dataPath = "/" + dataPath
            const val = this.resolver.resolveJsonPointer(dataPath)
            if (val !== undefined) return EvalResult.ok(val)
        }

        const obj = this.evalNode(expr.obj!)
        if (!obj.success) return obj
        const combined = obj.value!.value + "/" + idx
        const val = this.resolver.resolveJsonPointer(combined)
        if (val === undefined) {
            return EvalResult.fail(`path not found: ${combined}`)
        }
        return EvalResult.ok(val)
    }

    private evalTemplateLiteral(expr: Expr): EvalResult {
        const parts = expr.templateParts
        const exprs = expr.templateExprs
        if (parts === undefined || exprs === undefined) {
            // Plain backtick string without interpolation
            const raw = expr.value
            if (raw !== undefined) return EvalResult.ok(Value.str(raw as string))
            return EvalResult.fail("Template literal has no value")
        }
        // Evaluate and concatenate all parts
        let result = ""
        for (let i = 0; i < parts.length; i++) {
            result = result + parts[i]
            if (i < exprs.length) {
                const evalResult = this.evalNode(exprs[i])
                if (!evalResult.success) return evalResult
                result = result + evalResult.value!.toString()
            }
        }
        return EvalResult.ok(Value.str(result))
    }

    private evalFuncCall(expr: Expr): EvalResult {
        const callee = expr.callee
        if (callee === undefined || callee.kind !== ExprKind.VARIABLE) {
            return EvalResult.fail("Invalid function call")
        }

        const funcName = callee.name!

        if (funcName === "__jsonPointer") {
            const args = expr.args
            if (args !== undefined && args.length === 1) {
                const argResult = this.evalNode(args[0])
                if (!argResult.success) return argResult
                const path = argResult.value!.toString()
                const val = this.resolver.resolveJsonPointer(path)
                if (val !== undefined) return EvalResult.ok(val)
                // Missing JSON pointer path → empty string (per ErrorCode 3204 handling)
                return EvalResult.ok(Value.str(""))
            }
            return EvalResult.fail("__jsonPointer requires 1 argument")
        }

        const args: Value[] = []
        const fnArgs = expr.args
        if (fnArgs !== undefined) {
            for (let i = 0; i < fnArgs.length; i++) {
                const result = this.evalNode(fnArgs[i])
                if (!result.success) return result
                args.push(result.value!)
            }
        }

        return this.resolver.callFunction(funcName, args)
    }
}
