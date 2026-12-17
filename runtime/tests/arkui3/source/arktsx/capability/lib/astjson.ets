/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { ExtensionError } from "./errors"
import { ModuleAst, Expr, ExprKind, Stmt, StmtKind, FunctionDecl, ExternDecl, Param } from "./ast"
import { parseValueType, ValueType } from "./types"

/**
 * The AST as a wire format — the compiler's real input.
 *
 * The compiler proper (`ProgramCompiler`) has always taken an AST; this file
 * makes that boundary explicit and serializable, so the front end is swappable:
 *
 *  - the language's own parser (`parseExtension`), for source text;
 *  - a Deal front end, when the `.deal` subset lands — it lowers to *this* AST
 *    rather than to pandasm, which is what keeps one back end behind both;
 *  - a model, emitting the AST directly — no parser, no syntax errors to repair.
 *
 * Version is part of the format and checked on read: a wire format without one
 * is a format nobody can change. Fields whose position matters for diagnostics
 * (`line`, `column`) are optional; absent means "no position", never zero.
 */
export const AST_FORMAT_VERSION: int = 1

const KIND = "kind"
const VALUE = "value"

export function moduleAstFromJson(text: string): ModuleAst {
    let root: jsonx.JsonElement
    try {
        root = JSON.parseJsonElement(text)
    } catch (error) {
        throw new ExtensionError("ast", `not valid JSON: ${error}`)
    }
    const version = intField(root, "version", "root")
    if (version !== AST_FORMAT_VERSION) {
        throw new ExtensionError("ast", `root.version is ${version}, this compiler reads ${AST_FORMAT_VERSION}`)
    }
    const moduleAst = new ModuleAst()
    moduleAst.name = stringField(root, "module", "root")

    const externs = root.tryGetElement("externs")
    if (externs !== undefined) {
        const externArray = externs.tryAsArray()
        if (externArray === undefined) fail("root.externs", "expected an array")
        const list = externArray
        for (let i = 0; i < list.length; i++) {
            moduleAst.externs.push(readExtern(list[i], `root.externs[${i}]`))
        }
    }

    const functionArray = requiredArray(root, "functions", "root")
    for (let i = 0; i < functionArray.length; i++) {
        moduleAst.functions.push(readFunction(functionArray[i], `root.functions[${i}]`))
    }
    if (moduleAst.functions.length === 0) {
        throw new ExtensionError("ast", "root.functions is empty — nothing would be callable")
    }
    return moduleAst
}

/**
 * The inverse, and the reason this format is learnable: parsing a source and
 * printing it as AST gives whoever writes the AST — a person, a model, another
 * front end — a worked example of every construct.
 */
export function moduleAstToJson(moduleAst: ModuleAst): string {
    const root = new jsonx.JsonElement()
    root.setElement("version", jsonx.JsonElement.createInteger(AST_FORMAT_VERSION))
    root.setElement("module", jsonx.JsonElement.createString(moduleAst.name))

    const externs = new Array<jsonx.JsonElement>()
    for (const declared of moduleAst.externs) {
        externs.push(writeExtern(declared))
    }
    root.setElement("externs", jsonx.JsonElement.createArray(externs))

    const functions = new Array<jsonx.JsonElement>()
    for (const fn of moduleAst.functions) {
        functions.push(writeFunction(fn))
    }
    root.setElement("functions", jsonx.JsonElement.createArray(functions))
    return JSON.stringifyJsonElement(root)
}

/** True when the text is an AST document rather than language source. */
export function looksLikeAstJson(text: string): boolean {
    for (let i = 0; i < text.length; i++) {
        const c = text.substring(i, i + 1)
        if (c === " " || c === "\n" || c === "\r" || c === "\t") continue
        return c === "{"
    }
    return false
}

// --- reading --------------------------------------------------------------

function fail(where: string, message: string): never {
    throw new ExtensionError("ast", `${where}: ${message}`)
}

function line(element: jsonx.JsonElement): int {
    const value = element.tryGetElement("line")
    if (value === undefined) return 0
    const at = value.tryAsInteger()
    return at === undefined ? 0 : at
}

function column(element: jsonx.JsonElement): int {
    const value = element.tryGetElement("column")
    if (value === undefined) return 0
    const at = value.tryAsInteger()
    return at === undefined ? 0 : at
}

function stringField(element: jsonx.JsonElement, key: string, where: string): string {
    const value = element.tryGetElement(key)
    if (value === undefined) fail(where, `missing '${key}'`)
    const text = value.tryAsString()
    if (text === undefined) fail(`${where}.${key}`, "expected a string")
    return text
}

function intField(element: jsonx.JsonElement, key: string, where: string): int {
    const value = element.tryGetElement(key)
    if (value === undefined) fail(where, `missing '${key}'`)
    const parsed = value.tryAsInteger()
    if (parsed === undefined) fail(`${where}.${key}`, "expected an integer")
    return parsed
}

function requiredArray(element: jsonx.JsonElement, key: string, where: string): Array<jsonx.JsonElement> {
    const value = element.tryGetElement(key)
    if (value === undefined) fail(where, `missing '${key}'`)
    const array = value.tryAsArray()
    if (array === undefined) fail(`${where}.${key}`, "expected an array")
    return array
}

function readType(element: jsonx.JsonElement, key: string, where: string): ValueType {
    const text = stringField(element, key, where)
    return parseValueType(text, line(element), column(element), "ast")
}

function readParams(element: jsonx.JsonElement, where: string): Param[] {
    const params: Param[] = []
    const value = element.tryGetElement("params")
    if (value === undefined) return params
    const array = value.tryAsArray()
    if (array === undefined) fail(`${where}.params`, "expected an array")
    for (let i = 0; i < array.length; i++) {
        const item = array[i]
        params.push(new Param(stringField(item, "name", `${where}.params[${i}]`),
            readType(item, "type", `${where}.params[${i}]`)))
    }
    return params
}

function readExtern(element: jsonx.JsonElement, where: string): ExternDecl {
    const declared = new ExternDecl()
    declared.name = stringField(element, "name", where)
    declared.symbol = stringField(element, "symbol", where)
    declared.params = readParams(element, where)
    declared.returnType = readType(element, "returns", where)
    declared.line = line(element)
    declared.column = column(element)
    return declared
}

function readFunction(element: jsonx.JsonElement, where: string): FunctionDecl {
    const declared = new FunctionDecl()
    declared.name = stringField(element, "name", where)
    declared.params = readParams(element, where)
    declared.returnType = readType(element, "returns", where)
    declared.line = line(element)
    declared.column = column(element)
    const body = requiredArray(element, "body", where)
    declared.body = readStatements(body, `${where}.body`)
    return declared
}

function readStatements(elements: Array<jsonx.JsonElement>, where: string): Stmt[] {
    const statements: Stmt[] = []
    for (let i = 0; i < elements.length; i++) {
        statements.push(readStatement(elements[i], `${where}[${i}]`))
    }
    return statements
}

function readStatement(element: jsonx.JsonElement, where: string): Stmt {
    const statement = new Stmt()
    statement.line = line(element)
    statement.column = column(element)
    const kind = stringField(element, KIND, where)
    if (kind === "let" || kind === "assign") {
        statement.kind = kind === "let" ? StmtKind.Let : StmtKind.Assign
        statement.name = stringField(element, "name", where)
        statement.value = readExpression(required(element, VALUE, where), `${where}.value`)
        return statement
    }
    if (kind === "if") {
        statement.kind = StmtKind.If
        statement.condition = readExpression(required(element, "condition", where), `${where}.condition`)
        statement.body = readStatements(requiredArray(element, "body", where), `${where}.body`)
        const otherwise = element.tryGetElement("else")
        if (otherwise !== undefined) {
            const array = otherwise.tryAsArray()
            if (array === undefined) fail(`${where}.else`, "expected an array")
            statement.elseBody = readStatements(array, `${where}.else`)
        }
        return statement
    }
    if (kind === "while") {
        statement.kind = StmtKind.While
        statement.condition = readExpression(required(element, "condition", where), `${where}.condition`)
        statement.body = readStatements(requiredArray(element, "body", where), `${where}.body`)
        return statement
    }
    if (kind === "return") {
        statement.kind = StmtKind.Return
        const value = element.tryGetElement(VALUE)
        if (value !== undefined) {
            statement.value = readExpression(value, `${where}.value`)
        }
        return statement
    }
    if (kind === "call") {
        statement.kind = StmtKind.Expression
        statement.value = readExpression(required(element, VALUE, where), `${where}.value`)
        return statement
    }
    fail(where, `unknown statement kind '${kind}' (let, assign, if, while, return, call)`)
}

function readExpression(element: jsonx.JsonElement, where: string): Expr {
    const expression = new Expr()
    expression.line = line(element)
    expression.column = column(element)
    const kind = stringField(element, KIND, where)
    if (kind === "int") {
        expression.kind = ExprKind.IntLiteral
        expression.intValue = intField(element, VALUE, where)
        return expression
    }
    if (kind === "long") {
        expression.kind = ExprKind.LongLiteral
        const value = required(element, VALUE, where).tryAsLong()
        if (value === undefined) fail(`${where}.value`, "expected an integer")
        expression.longValue = value
        return expression
    }
    if (kind === "float") {
        expression.kind = ExprKind.FloatLiteral
        const value = required(element, VALUE, where).tryAsDouble()
        if (value === undefined) fail(`${where}.value`, "expected a number")
        expression.floatValue = value
        return expression
    }
    if (kind === "string") {
        expression.kind = ExprKind.StringLiteral
        expression.stringValue = stringField(element, VALUE, where)
        return expression
    }
    if (kind === "bool") {
        expression.kind = ExprKind.BoolLiteral
        const value = required(element, VALUE, where).tryAsBoolean()
        if (value === undefined) fail(`${where}.value`, "expected true or false")
        expression.boolValue = value
        return expression
    }
    if (kind === "name") {
        expression.kind = ExprKind.Identifier
        expression.name = stringField(element, "name", where)
        return expression
    }
    if (kind === "unary") {
        expression.kind = ExprKind.Unary
        expression.op = stringField(element, "op", where)
        expression.operand = readExpression(required(element, "operand", where), `${where}.operand`)
        return expression
    }
    if (kind === "binary") {
        expression.kind = ExprKind.Binary
        expression.op = stringField(element, "op", where)
        expression.left = readExpression(required(element, "left", where), `${where}.left`)
        expression.right = readExpression(required(element, "right", where), `${where}.right`)
        return expression
    }
    if (kind === "call") {
        expression.kind = ExprKind.Call
        expression.name = stringField(element, "name", where)
        const args = element.tryGetElement("args")
        if (args !== undefined) {
            const array = args.tryAsArray()
            if (array === undefined) fail(`${where}.args`, "expected an array")
            for (let i = 0; i < array.length; i++) {
                expression.args.push(readExpression(array[i], `${where}.args[${i}]`))
            }
        }
        return expression
    }
    fail(where, `unknown expression kind '${kind}' (int, long, float, string, bool, name, unary, binary, call)`)
}

function required(element: jsonx.JsonElement, key: string, where: string): jsonx.JsonElement {
    const value = element.tryGetElement(key)
    if (value === undefined) fail(where, `missing '${key}'`)
    return value
}

// --- writing --------------------------------------------------------------

function writeType(type: ValueType): jsonx.JsonElement {
    return jsonx.JsonElement.createString(typeNameOf(type))
}

function typeNameOf(type: ValueType): string {
    if (type === ValueType.I32) return "i32"
    if (type === ValueType.I64) return "i64"
    if (type === ValueType.F64) return "f64"
    if (type === ValueType.BOOL) return "bool"
    if (type === ValueType.STRING) return "string"
    return "void"
}

function writeParams(params: Param[]): jsonx.JsonElement {
    const elements = new Array<jsonx.JsonElement>()
    for (const param of params) {
        const item = new jsonx.JsonElement()
        item.setElement("name", jsonx.JsonElement.createString(param.name))
        item.setElement("type", writeType(param.type))
        elements.push(item)
    }
    return jsonx.JsonElement.createArray(elements)
}

function writeExtern(declared: ExternDecl): jsonx.JsonElement {
    const element = new jsonx.JsonElement()
    element.setElement("name", jsonx.JsonElement.createString(declared.name))
    element.setElement("symbol", jsonx.JsonElement.createString(declared.symbol))
    element.setElement("params", writeParams(declared.params))
    element.setElement("returns", writeType(declared.returnType))
    return element
}

function writeFunction(fn: FunctionDecl): jsonx.JsonElement {
    const element = new jsonx.JsonElement()
    element.setElement("name", jsonx.JsonElement.createString(fn.name))
    element.setElement("params", writeParams(fn.params))
    element.setElement("returns", writeType(fn.returnType))
    const body = new Array<jsonx.JsonElement>()
    for (const statement of fn.body) body.push(writeStatement(statement))
    element.setElement("body", jsonx.JsonElement.createArray(body))
    return element
}

function writeStatements(statements: Stmt[]): jsonx.JsonElement {
    const elements = new Array<jsonx.JsonElement>()
    for (const statement of statements) elements.push(writeStatement(statement))
    return jsonx.JsonElement.createArray(elements)
}

function writeStatement(statement: Stmt): jsonx.JsonElement {
    const element = new jsonx.JsonElement()
    if (statement.kind === StmtKind.Let || statement.kind === StmtKind.Assign) {
        element.setElement(KIND, jsonx.JsonElement.createString(statement.kind === StmtKind.Let ? "let" : "assign"))
        element.setElement("name", jsonx.JsonElement.createString(statement.name))
        element.setElement(VALUE, writeExpression(statement.value!))
        return element
    }
    if (statement.kind === StmtKind.If) {
        element.setElement(KIND, jsonx.JsonElement.createString("if"))
        element.setElement("condition", writeExpression(statement.condition!))
        element.setElement("body", writeStatements(statement.body))
        element.setElement("else", writeStatements(statement.elseBody))
        return element
    }
    if (statement.kind === StmtKind.While) {
        element.setElement(KIND, jsonx.JsonElement.createString("while"))
        element.setElement("condition", writeExpression(statement.condition!))
        element.setElement("body", writeStatements(statement.body))
        return element
    }
    if (statement.kind === StmtKind.Return) {
        element.setElement(KIND, jsonx.JsonElement.createString("return"))
        if (statement.value !== undefined) {
            element.setElement(VALUE, writeExpression(statement.value!))
        }
        return element
    }
    element.setElement(KIND, jsonx.JsonElement.createString("call"))
    element.setElement(VALUE, writeExpression(statement.value!))
    return element
}

function writeExpression(expression: Expr): jsonx.JsonElement {
    const element = new jsonx.JsonElement()
    if (expression.kind === ExprKind.IntLiteral) {
        element.setElement(KIND, jsonx.JsonElement.createString("int"))
        element.setElement(VALUE, jsonx.JsonElement.createInteger(expression.intValue))
        return element
    }
    if (expression.kind === ExprKind.LongLiteral) {
        element.setElement(KIND, jsonx.JsonElement.createString("long"))
        element.setElement(VALUE, jsonx.JsonElement.createLong(expression.longValue))
        return element
    }
    if (expression.kind === ExprKind.FloatLiteral) {
        element.setElement(KIND, jsonx.JsonElement.createString("float"))
        element.setElement(VALUE, jsonx.JsonElement.createDouble(expression.floatValue))
        return element
    }
    if (expression.kind === ExprKind.StringLiteral) {
        element.setElement(KIND, jsonx.JsonElement.createString("string"))
        element.setElement(VALUE, jsonx.JsonElement.createString(expression.stringValue))
        return element
    }
    if (expression.kind === ExprKind.BoolLiteral) {
        element.setElement(KIND, jsonx.JsonElement.createString("bool"))
        element.setElement(VALUE, jsonx.JsonElement.createBoolean(expression.boolValue))
        return element
    }
    if (expression.kind === ExprKind.Identifier) {
        element.setElement(KIND, jsonx.JsonElement.createString("name"))
        element.setElement("name", jsonx.JsonElement.createString(expression.name))
        return element
    }
    if (expression.kind === ExprKind.Unary) {
        element.setElement(KIND, jsonx.JsonElement.createString("unary"))
        element.setElement("op", jsonx.JsonElement.createString(expression.op))
        element.setElement("operand", writeExpression(expression.operand!))
        return element
    }
    if (expression.kind === ExprKind.Binary) {
        element.setElement(KIND, jsonx.JsonElement.createString("binary"))
        element.setElement("op", jsonx.JsonElement.createString(expression.op))
        element.setElement("left", writeExpression(expression.left!))
        element.setElement("right", writeExpression(expression.right!))
        return element
    }
    element.setElement(KIND, jsonx.JsonElement.createString("call"))
    element.setElement("name", jsonx.JsonElement.createString(expression.name))
    const args = new Array<jsonx.JsonElement>()
    for (const argument of expression.args) args.push(writeExpression(argument))
    element.setElement("args", jsonx.JsonElement.createArray(args))
    return element
}
