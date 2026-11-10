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

// Pure evaluation of a parsed DEAL UI view against a typed state value,
// producing a concrete render tree (`RenderNode[]`). deal-ui is a typed
// language: the runtime carries a first-class `Value` (scalars, objects,
// arrays) rather than a JSON tree, so paths, actions and props stay typed.

import {
    ActionLiteral,
    ExprKind,
    ForEachNode,
    NamedArgument,
    UiCall,
    UiExpr,
    ViewDecl,
    ViewNode,
    ViewNodeKind,
    ViewProgram,
    simpleName,
} from "./ast"
import { DealRuntime, scalarLength } from "./deal-runtime"

export type ActionDispatcher = (name: string, fields: Value) => void

// --- Dynamic typed value model ---

export enum ValueKind {
    Null,
    Bool,
    IntValue,
    DoubleValue,
    StringValue,
    ObjectValue,
    ArrayValue,
    Token,
    /** A callable: an action a view was handed, passed on to a component's onClick. */
    Action,
    /**
     * A DEAL function used as a value — a function expression, a closure, a
     * top-level function passed by name, or a host function. [call] is what
     * invoking it runs.
     */
    Function,
    /**
     * A DEAL `bytes`: a mutable byte buffer the language owns. Assignment copies
     * the *reference*, like an array or a table; `===` compares identity.
     */
    Bytes,
    /**
     * An async operation: what an async call produces and `await` consumes.
     *
     * The spec is explicit that this is *not* a source-language value — it cannot be
     * stored, passed, returned, compared or inspected, and only a direct `await`
     * consumes one (the front end refuses `await` on anything but a call). An
     * interpreter still needs somewhere to put the result between the call and the
     * `await`, and this is that place, deliberately invisible to programs.
     */
    Async,
}

export class Value {
    kind: ValueKind = ValueKind.Null
    boolValue: boolean = false
    longValue: long = 0
    doubleValue: double = 0
    stringValue: string = ""
    fields: Map<string, Value> = new Map<string, Value>()
    /**
     * [ValueKind.ObjectValue] only: a table's **integer** keys, which v1.2 keeps in
     * a key space of their own rather than mixing them into `fields`. That separate
     * space is what three behaviours are made of: `keys()` returns exactly the
     * string keys (it walks `fields`), `delete t["1"]` is a *string* delete and so
     * cannot remove the integer key 1, and a value JSON described as an array is a
     * table that a declared `T[]` boundary can still read as a sequence. A class
     * instance never has any — its fields are named.
     */
    intFields: Map<int, Value> = new Map<int, Value>()
    elements: Value[] = []
    /** [ValueKind.Action] only: what invoking it does. */
    invoke: ((payload: Value | undefined) => void) | undefined = undefined
    /** [ValueKind.Function] only: what calling it returns. */
    call: ((args: Value[]) => Value) | undefined = undefined
    /**
     * [ValueKind.Bytes] only: the buffer itself. A `Uint8Array` is zero-filled when
     * allocated, which is exactly what DEAL's `bytes(n)` promises.
     */
    bytes: Uint8Array | undefined = undefined
    /** [ValueKind.Async] only: what the operation completed with. */
    completed: Value | undefined = undefined
    /**
     * The class a value is an instance of, for a DEAL class instance — empty for a
     * `table`, which is the distinction the language draws between the two. It is
     * a field of the value rather than an entry in `fields`, so it is invisible to
     * `has`, `delete` and std's `keys`.
     */
    className: string = ""
    /**
     * [ValueKind.Function] only: the function's canonical signature — its
     * parameter and result types, spelled as a type and compared as text, which is
     * what the corpus means by "differs byte-for-byte from the expected canonical
     * text". Empty means *unknown* (a builtin whose type is not declared anywhere),
     * and an unknown signature is never a mismatch: the check has nothing to
     * compare, and inventing a failure from that would be worse than missing one.
     */
    signature: string = ""

    static ofNull(): Value {
        return new Value()
    }

    static ofBool(value: boolean): Value {
        const result = new Value()
        result.kind = ValueKind.Bool
        result.boolValue = value
        return result
    }

    static ofInt(value: long): Value {
        const result = new Value()
        result.kind = ValueKind.IntValue
        result.longValue = value
        return result
    }

    static ofDouble(value: double): Value {
        const result = new Value()
        result.kind = ValueKind.DoubleValue
        result.doubleValue = value
        return result
    }

    static ofString(value: string): Value {
        const result = new Value()
        result.kind = ValueKind.StringValue
        result.stringValue = value
        return result
    }

    static ofToken(name: string): Value {
        const result = new Value()
        result.kind = ValueKind.Token
        result.stringValue = name
        return result
    }

    static ofObject(): Value {
        const result = new Value()
        result.kind = ValueKind.ObjectValue
        return result
    }

    /** A DEAL function value: what `call` runs, and how many arguments it wants. */
    static ofFunction(name: string, arity: int, call: (args: Value[]) => Value,
        signature: string = ""): Value {
        const result = new Value()
        result.kind = ValueKind.Function
        result.stringValue = name
        result.longValue = arity.toLong()
        result.signature = signature
        result.call = call
        return result
    }

    /**
     * An instance of a class, as the language means it: an object that is *not* a
     * table. The class name is a property of the value, which is what makes
     * `expected class instance` and `expected table` tellable apart at run time.
     */
    static ofInstance(className: string): Value {
        const result = new Value()
        result.kind = ValueKind.ObjectValue
        result.className = className
        return result
    }

    static ofAction(invoke: (payload: Value | undefined) => void): Value {
        const result = new Value()
        result.kind = ValueKind.Action
        result.invoke = invoke
        return result
    }

    static ofArray(): Value {
        const result = new Value()
        result.kind = ValueKind.ArrayValue
        return result
    }

    /** An async operation, already complete: what `await` then yields. */
    static ofAsync(result: Value): Value {
        const value = new Value()
        value.kind = ValueKind.Async
        value.completed = result
        return value
    }

    /** A zero-filled byte buffer: DEAL's `bytes(n)`. */
    static ofBytes(size: int): Value {
        const result = new Value()
        result.kind = ValueKind.Bytes
        result.bytes = new Uint8Array(size)
        return result
    }

    set(name: string, value: Value): void {
        this.fields.set(name, value)
    }

    get(name: string): Value | undefined {
        return this.fields.get(name)
    }

    /** The integer key `at`, or `undefined` where the table has none. */
    intAt(at: int): Value | undefined {
        return this.intFields.get(at)
    }

    setInt(at: int, value: Value): void {
        this.intFields.set(at, value)
    }

    /** How many integer keys are set — the length of an array-like table. */
    intCount(): int {
        return this.intKeysAscending().length
    }

    /** Whether any string key is set — a table with named fields as well. */
    hasStringKeys(): boolean {
        const names: string[] = []
        this.fields.forEach((value: Value, key: string): void => {
            names.push(key)
        })
        return names.length > 0
    }

    /**
     * The integer keys in ascending order. A table's integer part is read as a
     * sequence — a JSON array has to be written in index order, and a boundary that
     * converts one to a `T[]` walks it from the front — so the order is the
     * caller's need rather than the map's insertion order.
     */
    intKeysAscending(): int[] {
        const keys: int[] = []
        this.intFields.forEach((value: Value, key: int): void => {
            keys.push(key)
        })
        for (let i = 1; i < keys.length; i++) {
            const current = keys[i]
            let at = i - 1
            while (at >= 0 && keys[at] > current) {
                keys[at + 1] = keys[at]
                at = at - 1
            }
            keys[at + 1] = current
        }
        return keys
    }

    /** Whether the integer keys are exactly `0..n-1`: the shape a JSON array has. */
    isArrayShaped(): boolean {
        const keys = this.intKeysAscending()
        for (let i = 0; i < keys.length; i++) {
            if (keys[i] !== i) {
                return false
            }
        }
        return true
    }

    push(value: Value): void {
        this.elements.push(value)
    }

    asBool(): boolean {
        if (this.kind === ValueKind.Bool) {
            return this.boolValue
        }
        if (this.kind === ValueKind.IntValue) {
            return this.longValue != 0
        }
        if (this.kind === ValueKind.DoubleValue) {
            return this.doubleValue != 0
        }
        return false
    }

    asDouble(): double {
        if (this.kind === ValueKind.DoubleValue) {
            return this.doubleValue
        }
        if (this.kind === ValueKind.IntValue) {
            return this.longValue.toDouble()
        }
        if (this.kind === ValueKind.Bool) {
            return this.boolValue ? 1 : 0
        }
        return 0
    }
}

// --- Scoped name bindings ---

export class Env {
    private readonly parent: Env | undefined
    private values: Map<string, Value> = new Map<string, Value>()

    constructor(parent?: Env) {
        this.parent = parent
    }

    define(name: string, value: Value): void {
        this.values.set(name, value)
    }

    lookup(name: string): Value | undefined {
        const value = this.values.get(name)
        if (value !== undefined) {
            return value
        }
        const parent = this.parent
        if (parent !== undefined) {
            return parent.lookup(name)
        }
        return undefined
    }

    /**
     * Write into whichever scope already holds this name, and say whether one did.
     * A DEAL closure captures a *binding*, so an assignment inside a function
     * expression has to reach the scope that declared the variable rather than
     * making a new one in the closure's own scope.
     */
    assignExisting(name: string, value: Value): boolean {
        if (this.values.has(name)) {
            this.values.set(name, value)
            return true
        }
        const parent = this.parent
        return parent === undefined ? false : parent.assignExisting(name, value)
    }
}

// --- Resolved render tree ---

export enum PropKind {
    StringValue,
    IntValue,
    DoubleValue,
    Bool,
    Action,
    Token,
}

export class ResolvedProp {
    name: string = ""
    kind: PropKind = PropKind.StringValue
    stringValue: string = ""
    longValue: long = 0
    doubleValue: double = 0
    boolValue: boolean = false
    invoke: ((payload: Value | undefined) => void) | undefined = undefined
}

export class RenderNode {
    component: string = ""
    props: ResolvedProp[] = []
    children: RenderNode[] = []
    key: string = ""
}

// --- View evaluation ---

/**
 * How deep a chain of view calls may go. A view that reaches itself — directly
 * or through another — would otherwise recurse until the stack is exhausted and
 * abort the render pass, which no error handler can catch. The text is bounded
 * by the parser's own depth guard; this bounds the *evaluation*, which follows
 * view calls the text cannot see.
 *
 * 100 is far past any real screen (a nest that deep is unreadable) and far
 * short of the stack, so the guard only ever fires on a cycle.
 */
const MAX_VIEW_DEPTH: int = 100

export function evaluateProgram(
    program: ViewProgram,
    rootName: string,
    state: Value,
    dispatch: ActionDispatcher
): RenderNode[] {
    const root = findView(program, rootName)
    if (root === undefined) {
        return [textNode(`(missing root view "${rootName}")`)]
    }
    const env = new Env(undefined)
    env.define("state", state)
    const out: RenderNode[] = []
    evaluateBody(program, root.body, env, dispatch, out, 0)
    return out
}

function evaluateBody(
    program: ViewProgram,
    body: ViewNode[],
    env: Env,
    dispatch: ActionDispatcher,
    out: RenderNode[],
    depth: int
): void {
    for (let i = 0; i < body.length; i++) {
        const node = body[i]
        if (node.kind === ViewNodeKind.Call) {
            evaluateCall(program, node.call!, env, dispatch, out, depth)
        } else if (node.kind === ViewNodeKind.When) {
            const when = node.whenNode!
            const condition = evalExpr(when.condition!, env).asBool()
            if (condition) {
                evaluateBody(program, when.thenBody, env, dispatch, out, depth + 1)
            } else {
                evaluateBody(program, when.elseBody, env, dispatch, out, depth + 1)
            }
        } else {
            evaluateForEach(program, node.forEachNode!, env, dispatch, out, depth)
        }
    }
}

function evaluateForEach(
    program: ViewProgram,
    forEach: ForEachNode,
    env: Env,
    dispatch: ActionDispatcher,
    out: RenderNode[],
    depth: int
): void {
    const source = resolvePath(forEach.sourcePath!.path, env)
    if (source === undefined || source.kind !== ValueKind.ArrayValue) {
        return
    }
    const items = source.elements
    for (let i = 0; i < items.length; i++) {
        const itemEnv = new Env(env)
        itemEnv.define(forEach.itemName, items[i])
        const group = new RenderNode()
        group.key = evaluateKey(forEach.keyPath!, itemEnv)
        evaluateBody(program, forEach.body, itemEnv, dispatch, group.children, depth + 1)
        out.push(group)
    }
}

function evaluateCall(
    program: ViewProgram,
    call: UiCall,
    env: Env,
    dispatch: ActionDispatcher,
    out: RenderNode[],
    depth: int
): void {
    const name = simpleName(call.qualifiedName)
    // Only a bare call may name a view. `ui.Root(...)` is the component: without
    // this, a view named after a component shadows it for the whole file, and
    // `ui.Root` inside a view called Root calls the view — a cycle that renders
    // nothing rather than the screen the file describes.
    const view = isComponentCall(call.qualifiedName) ? undefined : findView(program, name)
    if (view !== undefined) {
        evaluateViewCall(view, call, env, dispatch, program, out, depth)
        return
    }
    const node = new RenderNode()
    node.component = name
    for (let i = 0; i < call.arguments.length; i++) {
        const arg = call.arguments[i]
        const action = arg.action
        if (action !== undefined) {
            node.props.push(actionProp(arg.name, action, env, dispatch))
        } else {
            const value = arg.value
            if (value !== undefined) {
                node.props.push(valueProp(arg.name, evalExpr(value, env)))
            }
        }
    }
    evaluateBody(program, call.body, env, dispatch, node.children, depth + 1)
    out.push(node)
}

function evaluateViewCall(
    view: ViewDecl,
    call: UiCall,
    env: Env,
    dispatch: ActionDispatcher,
    program: ViewProgram,
    out: RenderNode[],
    depth: int
): void {
    // A view that reaches itself stops here rather than at the stack limit: the
    // screen says what happened, and the rest of the view still renders.
    if (depth >= MAX_VIEW_DEPTH) {
        out.push(textNode("(view recursion: " + view.name + ")"))
        return
    }
    const subEnv = new Env(env)
    for (let i = 0; i < view.params.length; i++) {
        const param = view.params[i]
        const arg = findArgument(call.arguments, param.name)
        if (arg === undefined) {
            continue
        }
        const value = arg.value
        if (value !== undefined) {
            subEnv.define(param.name, evalExpr(value, env))
            continue
        }
        // An action literal is a value too: a view that takes `onClick: Action`
        // is handed the handler, and passes it to a component unchanged. Without
        // this the parameter stays unbound and the row's buttons do nothing.
        const action = arg.action
        if (action !== undefined) {
            const handler = actionProp(param.name, action, env, dispatch).invoke
            if (handler !== undefined) {
                subEnv.define(param.name, Value.ofAction(handler))
            }
        }
    }
    evaluateBody(program, view.body, subEnv, dispatch, out, depth + 1)
}

// --- Helpers ---

/** Whether a call is written against the component pack (`ui.Card(…)`). */
function isComponentCall(qualified: string): boolean {
    return qualified.startsWith("ui.")
}

function findView(program: ViewProgram, name: string): ViewDecl | undefined {
    for (let i = 0; i < program.views.length; i++) {
        if (program.views[i].name === name) {
            return program.views[i]
        }
    }
    return undefined
}

function findArgument(arguments_: NamedArgument[], name: string): NamedArgument | undefined {
    for (let i = 0; i < arguments_.length; i++) {
        if (arguments_[i].name === name) {
            return arguments_[i]
        }
    }
    return undefined
}

function firstSegment(path: string): string {
    const index = path.indexOf(".")
    if (index < 0) {
        return path
    }
    return path.substring(0, index)
}

function textNode(text: string): RenderNode {
    const node = new RenderNode()
    node.component = "Text"
    node.props.push(stringProp("value", text))
    return node
}

function stringProp(name: string, value: string): ResolvedProp {
    const prop = new ResolvedProp()
    prop.name = name
    prop.kind = PropKind.StringValue
    prop.stringValue = value
    return prop
}

function valueProp(name: string, value: Value): ResolvedProp {
    const prop = new ResolvedProp()
    prop.name = name
    if (value.kind === ValueKind.StringValue) {
        prop.kind = PropKind.StringValue
        prop.stringValue = value.stringValue
    } else if (value.kind === ValueKind.IntValue) {
        prop.kind = PropKind.IntValue
        prop.longValue = value.longValue
    } else if (value.kind === ValueKind.DoubleValue) {
        prop.kind = PropKind.DoubleValue
        prop.doubleValue = value.doubleValue
    } else if (value.kind === ValueKind.Bool) {
        prop.kind = PropKind.Bool
        prop.boolValue = value.boolValue
    } else if (value.kind === ValueKind.Token) {
        prop.kind = PropKind.Token
        prop.stringValue = value.stringValue
    } else if (value.kind === ValueKind.Action && value.invoke !== undefined) {
        // onClick: onToggle — the handler a view was handed, passed straight on.
        prop.kind = PropKind.Action
        prop.invoke = value.invoke
    } else {
        prop.kind = PropKind.StringValue
        prop.stringValue = ""
    }
    return prop
}

function actionProp(name: string, action: ActionLiteral, env: Env, dispatch: ActionDispatcher): ResolvedProp {
    const prop = new ResolvedProp()
    prop.name = name
    prop.kind = PropKind.Action
    prop.invoke = (payload: Value | undefined): void => {
        const fieldEnv = new Env(env)
        if (payload !== undefined) {
            fieldEnv.define("payload", payload)
        }
        const fields = Value.ofObject()
        for (let i = 0; i < action.fields.length; i++) {
            const field = action.fields[i]
            const value = field.value
            if (value !== undefined) {
                fields.set(field.name, evalExpr(value, fieldEnv))
            }
        }
        dispatch(simpleName(action.qualifiedName), fields)
    }
    return prop
}

function evaluateKey(keyPath: UiExpr, env: Env): string {
    const value = resolvePath(keyPath.path, env)
    if (value === undefined) {
        return ""
    }
    if (value.kind === ValueKind.StringValue) {
        return value.stringValue
    }
    if (value.kind === ValueKind.IntValue) {
        return value.longValue.toString()
    }
    return ""
}

// --- Expression evaluation ---

/**
 * Evaluate one expression against an environment. Exported for the logic
 * blocks, which must speak exactly the expression language the views do.
 */
export function evaluateExpression(expr: UiExpr, env: Env): Value {
    return evalExpr(expr, env)
}

function evalExpr(expr: UiExpr, env: Env): Value {
    switch (expr.kind) {
        case ExprKind.Null:
            return Value.ofNull()
        case ExprKind.Bool:
            return Value.ofBool(expr.booleanValue)
        case ExprKind.IntValue:
            return Value.ofInt(expr.intValue)
        case ExprKind.DoubleValue:
            return Value.ofDouble(expr.doubleValue)
        case ExprKind.StringValue:
            return Value.ofString(expr.stringValue)
        case ExprKind.Path: {
            const resolved = resolvePath(expr.path, env)
            if (resolved !== undefined) {
                return resolved
            }
            // A qualified path whose first segment is not a binding is a pack
            // token reference (e.g. `ui.spaceMd`); the renderer resolves the
            // token name to a value at the theme level.
            if (expr.path.indexOf(".") >= 0 && env.lookup(firstSegment(expr.path)) === undefined) {
                return Value.ofToken(simpleName(expr.path))
            }
            return Value.ofNull()
        }
        case ExprKind.Length: {
            const receiver = resolvePath(expr.path, env)
            if (receiver === undefined) {
                return Value.ofInt(0)
            }
            // Shared with length(): a string counts Unicode scalar values, not
            // UTF-16 units, so "aé中😀b" is five (DEAL:
            // stdlib/string/string-length-unicode-scalar).
            return lengthOf(receiver)
        }
        case ExprKind.ObjectLiteral: {
            const record = Value.ofObject()
            for (let i = 0; i < expr.keys.length; i++) {
                record.set(expr.keys[i], evalExpr(expr.elements[i], env))
            }
            return record
        }
        case ExprKind.ArrayLiteral: {
            const array = Value.ofArray()
            for (let i = 0; i < expr.elements.length; i++) {
                array.push(evalExpr(expr.elements[i], env))
            }
            return array
        }
        case ExprKind.Append: {
            const list = evalExpr(expr.left!, env)
            const appended = Value.ofArray()
            if (list.kind === ValueKind.ArrayValue) {
                for (let i = 0; i < list.elements.length; i++) {
                    appended.push(list.elements[i])
                }
            }
            appended.push(evalExpr(expr.right!, env))
            return appended
        }
        case ExprKind.Remove: {
            const list = evalExpr(expr.left!, env)
            const key = evalExpr(expr.right!, env)
            const kept = Value.ofArray()
            if (list.kind === ValueKind.ArrayValue) {
                // The FIRST element whose key matches is the one that goes. Ids are
                // unique by contract, so this is the same as dropping every match —
                // but a view that gives two records one id (a literal payload does
                // it) then loses a single row instead of the whole list.
                let dropped = false
                for (let i = 0; i < list.elements.length; i++) {
                    const element = list.elements[i]
                    if (!dropped && matchesKey(element, key)) {
                        dropped = true
                        continue
                    }
                    kept.push(element)
                }
            }
            return kept
        }
        case ExprKind.Has: {
            const element = resolvePath(expr.left?.path ?? "", env)
            if (element === undefined) {
                return Value.ofBool(false)
            }
            return Value.ofBool(element.kind !== ValueKind.Null)
        }
        case ExprKind.Not:
            return Value.ofBool(!evalExpr(expr.left!, env).asBool())
        case ExprKind.Negate: {
            const operand = evalExpr(expr.left!, env)
            if (operand.kind === ValueKind.IntValue) {
                return Value.ofInt(-operand.longValue)
            }
            return Value.ofDouble(-operand.asDouble())
        }
        case ExprKind.Add: {
            const left = evalExpr(expr.left!, env)
            const right = evalExpr(expr.right!, env)
            if (left.kind === ValueKind.StringValue || right.kind === ValueKind.StringValue) {
                return Value.ofString(valueToString(left) + valueToString(right))
            }
            if (left.kind === ValueKind.IntValue && right.kind === ValueKind.IntValue) {
                return Value.ofInt(left.longValue + right.longValue)
            }
            return Value.ofDouble(left.asDouble() + right.asDouble())
        }
        case ExprKind.Sub:
            return numericBinary(ExprKind.Sub, evalExpr(expr.left!, env), evalExpr(expr.right!, env))
        case ExprKind.Mul:
            return numericBinary(ExprKind.Mul, evalExpr(expr.left!, env), evalExpr(expr.right!, env))
        // Division follows the DEAL rule (see the language's
        // arithmetic/int32-div-rem-boundaries conformance case): int / int is
        // integer division truncating toward zero, and a double operand makes
        // the operation a double one — the same split `-` and `*` already make.
        // Division by zero reads as null: DEAL raises E8005 there, but an
        // expression here has no error channel, and "nothing drawn" is this
        // language's form of "no result".
        case ExprKind.Div: {
            const left = evalExpr(expr.left!, env)
            const right = evalExpr(expr.right!, env)
            if (right.asDouble() === 0) {
                return Value.ofNull()
            }
            if (left.kind === ValueKind.IntValue && right.kind === ValueKind.IntValue) {
                return Value.ofInt(left.longValue / right.longValue)
            }
            return Value.ofDouble(left.asDouble() / right.asDouble())
        }
        // The remainder takes the sign of the dividend, which is what the
        // language's own `%` does on integers (DEAL: -5 % 2 is -1, 5 % -2 is 1).
        case ExprKind.Mod: {
            const left = evalExpr(expr.left!, env)
            const right = evalExpr(expr.right!, env)
            if (right.asDouble() === 0) {
                return Value.ofNull()
            }
            if (left.kind === ValueKind.IntValue && right.kind === ValueKind.IntValue) {
                return Value.ofInt(left.longValue % right.longValue)
            }
            return Value.ofInt(left.asDouble().toLong() % right.asDouble().toLong())
        }
        case ExprKind.Less: {
            const order = compare(evalExpr(expr.left!, env), evalExpr(expr.right!, env))
            if (order === undefined) {
                return Value.ofBool(false)
            }
            return Value.ofBool(order < 0)
        }
        case ExprKind.LessEq: {
            const order = compare(evalExpr(expr.left!, env), evalExpr(expr.right!, env))
            if (order === undefined) {
                return Value.ofBool(false)
            }
            return Value.ofBool(order <= 0)
        }
        case ExprKind.Greater: {
            const order = compare(evalExpr(expr.left!, env), evalExpr(expr.right!, env))
            if (order === undefined) {
                return Value.ofBool(false)
            }
            return Value.ofBool(order > 0)
        }
        case ExprKind.GreaterEq: {
            const order = compare(evalExpr(expr.left!, env), evalExpr(expr.right!, env))
            if (order === undefined) {
                return Value.ofBool(false)
            }
            return Value.ofBool(order >= 0)
        }
        case ExprKind.Equal:
            return Value.ofBool(valuesEqual(evalExpr(expr.left!, env), evalExpr(expr.right!, env)))
        case ExprKind.NotEqual:
            return Value.ofBool(!valuesEqual(evalExpr(expr.left!, env), evalExpr(expr.right!, env)))
        // `` `a ${x} b` `` — every hole is formatted the way `+` formats one, so a
        // template can carry a number. (DEAL requires a string in a hole and has
        // no conversion to make one, which would leave a number unrenderable.)
        case ExprKind.TemplateLiteral: {
            let text = ""
            for (let i = 0; i < expr.elements.length; i++) {
                text += expr.texts[i] + valueToString(evalExpr(expr.elements[i], env))
            }
            return Value.ofString(text + expr.texts[expr.texts.length - 1])
        }
        // DEAL: arrays/index-*. An index outside the list has no element to read,
        // and this language has no error channel, so it reads as nothing —
        // the same shape as division by zero.
        case ExprKind.Index: {
            const receiver = evalExpr(expr.left!, env)
            const index = evalExpr(expr.right!, env).asDouble().toLong()
            if (receiver.kind !== ValueKind.ArrayValue) {
                return Value.ofNull()
            }
            if (index < 0 || index >= receiver.elements.length.toLong()) {
                return Value.ofNull()
            }
            return receiver.elements[index.toInt()]
        }
        case ExprKind.Call:
            return callBuiltin(expr, env)
        // Short-circuit, per the spec's operational semantics summary. Nothing
        // an expression can do today is observable here — paths only read, and
        // the arithmetic that could fail reads as null instead of raising — but
        // the right operand must not be evaluated once the left has decided.
        case ExprKind.And: {
            if (!evalExpr(expr.left!, env).asBool()) {
                return Value.ofBool(false)
            }
            return Value.ofBool(evalExpr(expr.right!, env).asBool())
        }
        case ExprKind.Or: {
            if (evalExpr(expr.left!, env).asBool()) {
                return Value.ofBool(true)
            }
            return Value.ofBool(evalExpr(expr.right!, env).asBool())
        }
        default:
            return Value.ofNull()
    }
}

function numericBinary(kind: ExprKind, left: Value, right: Value): Value {
    if (kind === ExprKind.Sub && left.kind === ValueKind.IntValue && right.kind === ValueKind.IntValue) {
        return Value.ofInt(left.longValue - right.longValue)
    }
    if (kind === ExprKind.Mul && left.kind === ValueKind.IntValue && right.kind === ValueKind.IntValue) {
        return Value.ofInt(left.longValue * right.longValue)
    }
    const l = left.asDouble()
    const r = right.asDouble()
    if (kind === ExprKind.Sub) {
        return Value.ofDouble(l - r)
    }
    return Value.ofDouble(l * r)
}

/**
 * Whether a list element is the one `remove` was given. A list of records is
 * keyed by `id`, and the key may be the record itself — which is what a view
 * sends when a row's button carries the row as its payload — or just the id. A
 * list of plain values matches by value.
 */
function matchesKey(element: Value, key: Value): boolean {
    if (key.kind === ValueKind.ObjectValue) {
        const keyId = key.get("id")
        if (keyId === undefined) {
            return element === key
        }
        return element.kind === ValueKind.ObjectValue && logicValuesEqual(element.get("id") ?? Value.ofNull(), keyId)
    }
    if (element.kind === ValueKind.ObjectValue) {
        const id = element.get("id")
        if (id !== undefined) {
            return logicValuesEqual(id, key)
        }
    }
    return logicValuesEqual(element, key)
}

function logicValuesEqual(left: Value, right: Value): boolean {
    if (left.kind === ValueKind.StringValue || right.kind === ValueKind.StringValue) {
        return left.stringValue === right.stringValue
    }
    if (left.kind === ValueKind.Bool || right.kind === ValueKind.Bool) {
        return left.asBool() === right.asBool()
    }
    return left.asDouble() === right.asDouble()
}


/**
 * The language's own functions. Each takes the arguments already evaluated, and
 * a call that cannot be answered reads as nothing rather than throwing: there is
 * no error channel in an expression.
 *
 * The names this dispatch answers to are listed in `builtins.ets`, which is what
 * the checker reads: a name here that is not there would be reported as unknown.
 */
function callBuiltin(expr: UiExpr, env: Env): Value {
    const name = expr.path
    const count = expr.elements.length
    if (name === "int" || name === "number") {
        if (count !== 1) {
            return Value.ofNull()
        }
        const argument = evalExpr(expr.elements[0], env)
        // DEAL: runtime/int-convert{,null,noninteger}. A value that is not a
        // number has no conversion; int() truncates toward zero.
        if (argument.kind !== ValueKind.IntValue && argument.kind !== ValueKind.DoubleValue) {
            return Value.ofNull()
        }
        if (name === "int") {
            return Value.ofInt(argument.asDouble().toLong())
        }
        return Value.ofDouble(argument.asDouble())
    }
    // `replace` is the one name that serves both a string and a list: three
    // arguments either way, and the first one says which. A list replaces the
    // record whose key matches; a string replaces every occurrence of a part.
    if (name === "replace" && count === 3) {
        const subject = evalExpr(expr.elements[0], env)
        if (subject.kind === ValueKind.ArrayValue) {
            return replaceInList(subject, evalExpr(expr.elements[1], env), evalExpr(expr.elements[2], env))
        }
    }
    if (name === "length") {
        if (count !== 1) {
            return Value.ofNull()
        }
        return lengthOf(evalExpr(expr.elements[0], env))
    }
    if (name === "floor" || name === "ceil" || name === "round" || name === "abs") {
        if (count !== 1) {
            return Value.ofNull()
        }
        const argument = evalExpr(expr.elements[0], env)
        if (argument.kind !== ValueKind.IntValue && argument.kind !== ValueKind.DoubleValue) {
            return Value.ofNull()
        }
        const value = argument.asDouble()
        if (name === "abs") {
            return argument.kind === ValueKind.IntValue
                ? Value.ofInt(argument.longValue < 0 ? -argument.longValue : argument.longValue)
                : Value.ofDouble(value < 0 ? -value : value)
        }
        if (name === "floor") {
            return Value.ofDouble(Math.floor(value))
        }
        if (name === "ceil") {
            return Value.ofDouble(Math.ceil(value))
        }
        return Value.ofDouble(Math.round(value))
    }
    return callStringBuiltin(name, expr, env)
}

/**
 * The `std/string` helpers. Positions and counts are Unicode scalar values, not
 * UTF-16 units — DEAL: stdlib/string/substring-unicode, stdlib/string/length-unicode —
 * so "aé中😀b" is five long and substring(1, 2) is "é".
 */
function callStringBuiltin(name: string, expr: UiExpr, env: Env): Value {
    const count = expr.elements.length
    if (count < 1) {
        return Value.ofNull()
    }
    const subject = evalExpr(expr.elements[0], env)
    if (subject.kind !== ValueKind.StringValue) {
        return Value.ofNull()
    }
    const text = subject.stringValue

    if (name === "trim" && count === 1) {
        return Value.ofString(text.trim())
    }
    if (name === "contains" || name === "startsWith" || name === "endsWith") {
        if (count !== 2) {
            return Value.ofNull()
        }
        const part = evalExpr(expr.elements[1], env)
        if (part.kind !== ValueKind.StringValue) {
            return Value.ofNull()
        }
        const needle = part.stringValue
        if (name === "contains") {
            return Value.ofBool(text.includes(needle))
        }
        if (name === "startsWith") {
            return Value.ofBool(text.startsWith(needle))
        }
        return Value.ofBool(text.endsWith(needle))
    }
    if (name === "replace") {
        if (count !== 3) {
            return Value.ofNull()
        }
        const from = evalExpr(expr.elements[1], env)
        const to = evalExpr(expr.elements[2], env)
        if (from.kind !== ValueKind.StringValue || to.kind !== ValueKind.StringValue) {
            return Value.ofNull()
        }
        return Value.ofString(text.replaceAll(from.stringValue, to.stringValue))
    }
    if (name === "split") {
        if (count !== 2) {
            return Value.ofNull()
        }
        const separator = evalExpr(expr.elements[1], env)
        if (separator.kind !== ValueKind.StringValue) {
            return Value.ofNull()
        }
        const pieces = text.split(separator.stringValue)
        const result = Value.ofArray()
        for (let i = 0; i < pieces.length; i++) {
            result.push(Value.ofString(pieces[i]))
        }
        return result
    }
    if (name === "substring") {
        if (count !== 3) {
            return Value.ofNull()
        }
        const start = evalExpr(expr.elements[1], env).asDouble().toLong()
        const end = evalExpr(expr.elements[2], env).asDouble().toLong()
        return Value.ofString(scalarSubstring(text, start.toInt(), end.toInt()))
    }
    return Value.ofNull()
}


/**
 * `replace(list, key, record)` — the record whose key matches takes the new
 * record's place and keeps its position. This is how a record is edited: the
 * alternative is remove-then-append, which works but moves the row to the end of
 * the list, so a table reorders itself every time a row is touched.
 *
 * The key matches the way [remove] matches: by `id` when both carry one. A key
 * that matches nothing leaves the list alone.
 */
function replaceInList(list: Value, key: Value, record: Value): Value {
    const result = Value.ofArray()
    if (list.kind !== ValueKind.ArrayValue) {
        return result
    }
    // Two ways to name the element, tried in that order:
    //
    //  - **by `id`**, which is what a list of records has and what `remove` uses;
    //  - **by position**, for a list of scalars: `replace(cells, i, "X")`. A
    //    scalar has no id to match, and an integer key plainly means the slot —
    //    matching it against the elements instead is how a board ends up filled
    //    from the left however you play it.
    //
    // A key that names nothing leaves the list alone.
    let at = indexKeyedBy(list.elements, key)
    if (at < 0 && key.kind === ValueKind.IntValue) {
        const position = key.longValue.toInt()
        if (position >= 0 && position < list.elements.length) {
            at = position
        }
    }
    for (let i = 0; i < list.elements.length; i++) {
        result.push(i === at ? record : list.elements[i])
    }
    return result
}

/**
 * The position of the record `key` names through its `id`, or -1.
 *
 * Only an element that *has* an id can be named this way. A scalar has nothing
 * to match by, and comparing the element to the key instead compares *values* —
 * which for any key that is not a string is `element === ""`, since an empty
 * string is what a value of another kind carries in `stringValue`.
 */
function indexKeyedBy(elements: Value[], key: Value): int {
    for (let i = 0; i < elements.length; i++) {
        const element = elements[i]
        if (element.kind !== ValueKind.ObjectValue) {
            continue
        }
        const id = element.get("id")
        if (id === undefined) {
            continue
        }
        const wanted = key.kind === ValueKind.ObjectValue ? key.get("id") : key
        if (wanted !== undefined && logicValuesEqual(id, wanted)) {
            return i
        }
    }
    return -1
}

/** The characters of `text` from scalar position `start` up to `end`. */
function scalarSubstring(text: string, start: int, end: int): string {
    let result = ""
    let position: int = 0
    let index: int = 0
    while (index < text.length) {
        const width = codePointWidth(text, index)
        if (position >= start && position < end) {
            result += text.substring(index, index + width)
        }
        position++
        index += width
    }
    return result
}

/** A list's element count, or a string's count in Unicode scalar values. */
function lengthOf(value: Value): Value {
    if (value.kind === ValueKind.ArrayValue) {
        return Value.ofInt(value.elements.length.toLong())
    }
    if (value.kind === ValueKind.StringValue) {
        // DEAL counts Unicode scalar values. The compiled tier calls the same
        // function through the runtime, so the two cannot disagree.
        return Value.ofInt(scalarLength(value.stringValue).toLong())
    }
    return Value.ofInt(0)
}

/**
 * Orders two values, or returns undefined when the pair has no ordering.
 *
 * The DEAL spec admits `< <= > >=` only for int vs int, number vs number and
 * string vs string. A pair outside those has no ordering at all, so every
 * relational operator on it is false — not the 0-vs-0 tie that comparing both
 * as numbers would produce.
 *
 * int and double are ordered together here, a deliberate widening: this
 * language has no static types, so `state.price < 10.5` has to work whatever
 * kind the state happens to hold.
 */
function compare(left: Value, right: Value): int | undefined {
    if (left.kind === ValueKind.StringValue && right.kind === ValueKind.StringValue) {
        return compareStrings(left.stringValue, right.stringValue)
    }
    if (!isNumeric(left) || !isNumeric(right)) {
        return undefined
    }
    const l = left.asDouble()
    const r = right.asDouble()
    if (l < r) {
        return -1
    }
    if (l > r) {
        return 1
    }
    return 0
}

function isNumeric(value: Value): boolean {
    return value.kind === ValueKind.IntValue || value.kind === ValueKind.DoubleValue
}

/**
 * Orders two strings by Unicode scalar value, which is the rule the spec gives
 * ("Strings compare by Unicode scalar-value sequence"). A plain UTF-16
 * code-unit comparison would place an astral character — encoded as a surrogate
 * pair beginning at D800 — below U+E000, where by scalar value it belongs
 * above; the pair is decoded here so the order matches the spec.
 */
function compareStrings(left: string, right: string): int {
    let i: int = 0
    let j: int = 0
    while (i < left.length && j < right.length) {
        const leftCode = codePointAt(left, i)
        const rightCode = codePointAt(right, j)
        if (leftCode !== rightCode) {
            return leftCode < rightCode ? -1 : 1
        }
        i += codePointWidth(left, i)
        j += codePointWidth(right, j)
    }
    if (i < left.length) {
        return 1
    }
    if (j < right.length) {
        return -1
    }
    return 0
}

/** Char codes for the surrogate range, and the base an astral scalar is offset from. */
const CHAR_HIGH_SURROGATE_MIN: int = 55296 // 0xD800
const CHAR_HIGH_SURROGATE_MAX: int = 56319 // 0xDBFF
const CHAR_LOW_SURROGATE_MIN: int = 56320 // 0xDC00
const CHAR_LOW_SURROGATE_MAX: int = 57343 // 0xDFFF
const CHAR_ASTRAL_BASE: int = 65536 // 0x10000

function isHighSurrogate(code: int): boolean {
    return code >= CHAR_HIGH_SURROGATE_MIN && code <= CHAR_HIGH_SURROGATE_MAX
}

function isLowSurrogate(code: int): boolean {
    return code >= CHAR_LOW_SURROGATE_MIN && code <= CHAR_LOW_SURROGATE_MAX
}

/** Whether the two units at `index` form one astral scalar rather than two scalars. */
function isSurrogatePair(text: string, index: int): boolean {
    return isHighSurrogate(text.charCodeAt(index)) && index + 1 < text.length &&
        isLowSurrogate(text.charCodeAt(index + 1))
}

function codePointAt(text: string, index: int): int {
    const unit = text.charCodeAt(index)
    if (isSurrogatePair(text, index)) {
        const low = text.charCodeAt(index + 1)
        return CHAR_ASTRAL_BASE + (unit - CHAR_HIGH_SURROGATE_MIN) * 1024 + (low - CHAR_LOW_SURROGATE_MIN)
    }
    return unit
}

/** How many UTF-16 units the scalar at `index` occupies. */
function codePointWidth(text: string, index: int): int {
    return isSurrogatePair(text, index) ? 2 : 1
}

function valuesEqual(left: Value, right: Value): boolean {
    // DEAL: equality/reference-identity-composite and equality/table-reference-
    // identity — a mutable composite compares by reference identity, so two
    // records with equal content are not equal and only an alias of the same
    // value is. Falling through to the numeric comparison below would compare
    // both as 0 and call every pair of records equal.
    if (left.kind === ValueKind.ObjectValue || left.kind === ValueKind.ArrayValue ||
        right.kind === ValueKind.ObjectValue || right.kind === ValueKind.ArrayValue) {
        return left === right
    }
    if (left.kind === ValueKind.Null || right.kind === ValueKind.Null) {
        return left.kind === right.kind
    }
    if (left.kind === ValueKind.StringValue || right.kind === ValueKind.StringValue) {
        return left.kind === ValueKind.StringValue && right.kind === ValueKind.StringValue &&
            left.stringValue === right.stringValue
    }
    if (left.kind === ValueKind.Bool || right.kind === ValueKind.Bool) {
        return left.kind === ValueKind.Bool && right.kind === ValueKind.Bool &&
            left.boolValue === right.boolValue
    }
    return left.asDouble() === right.asDouble()
}

function valueToString(value: Value): string {
    if (value.kind === ValueKind.StringValue || value.kind === ValueKind.Token) {
        return value.stringValue
    }
    if (value.kind === ValueKind.IntValue) {
        return DealRuntime.intToString(value.longValue)
    }
    if (value.kind === ValueKind.DoubleValue) {
        return DealRuntime.numberToString(value.doubleValue)
    }
    if (value.kind === ValueKind.Bool) {
        return DealRuntime.boolToString(value.boolValue)
    }
    return "null"
}

function resolvePath(path: string, env: Env): Value | undefined {
    const segments = path.split(".")
    if (segments.length === 0) {
        return undefined
    }
    let current = env.lookup(segments[0])
    if (current === undefined) {
        return undefined
    }
    for (let i = 1; i < segments.length; i++) {
        if (current!.kind !== ValueKind.ObjectValue) {
            return undefined
        }
        current = current!.get(segments[i])
        if (current === undefined) {
            return undefined
        }
    }
    return current
}
