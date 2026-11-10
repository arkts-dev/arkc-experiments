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

// What a view file's logic means.
//
// The syntax is the parser's (`parser.ets`, `parseProgram`), and it is real:
//
//   state {
//     total = 0
//     orders = []
//   }
//
//   update AddItem {
//     total = total + payload.price
//     orders = append(orders, payload)
//   }
//
// Statements are `path = expression`, and the expression is the view language's
// own — the same parser and evaluator the views use, so there is one expression
// language and one set of semantics. The two additions are append(list, value)
// and remove(list, key), which exist because a logic statement's whole job is
// usually to change a list.
//
// This module is the other half: seeding the state from the `state` block, and
// applying an action's statements when a view dispatches it. The language's own
// home for logic remains a sibling `.deal` file (`../deal-ui/docs/`), which this
// player does not execute.

import { LogicStatement, LogicStatementKind, ViewLogic } from "./ast"
import { Env, Value, ValueKind, evaluateExpression } from "./runtime"

/** The initial state a logic block declares, as an object value. */
export function initialStateFrom(logic: ViewLogic): Value {
    const state = Value.ofObject()
    applyStatements(logic.initial, state, Value.ofObject())
    return state
}

/**
 * Apply one action's statements to a copy of the state and return it. An
 * unknown action returns the state unchanged, so a button naming something the
 * file does not implement is inert rather than an error.
 */
export function applyViewAction(
    logic: ViewLogic,
    state: Value,
    action: string,
    payload: Value | undefined
): Value {
    const statements = logic.statementsFor(action)
    if (statements === undefined) {
        return state
    }
    const next = copyObject(state)
    // applyStatements binds `state` and `payload` itself; this used to build a
    // second Env and pass it nowhere.
    applyStatements(statements, next, payload ?? Value.ofNull())
    return next
}

function applyStatements(statements: LogicStatement[], state: Value, payload: Value): void {
    const env = new Env(undefined)
    env.define("state", state)
    env.define("payload", payload)
    for (let i = 0; i < statements.length; i++) {
        // Re-bind before each statement: `total = total + payload.price` reads
        // `total` as a bare name, and a later statement must see what an earlier
        // one wrote.
        bindStateFields(env, state)
        const statement = statements[i]
        // DEAL: control-flow/if-else. The branch is chosen from the state as it
        // stands at this point in the block, so an earlier statement's write is
        // visible to the condition.
        if (statement.kind === LogicStatementKind.If) {
            const taken = evaluateExpression(statement.condition, env).asBool()
            applyStatements(taken ? statement.thenBody : statement.elseBody, state, payload)
            continue
        }
        const value = evaluateExpression(statement.value, env)
        const index = statement.index
        if (index === undefined) {
            assignPath(state, statement.path, value)
        } else {
            assignElement(state, statement.path, evaluateExpression(index, env), value)
        }
    }
}

/**
 * Expose the state's fields as bare names, so a statement reads `total` rather
 * than `state.total`. A field the state does not have yet stays unbound and
 * evaluates to nothing, which is what the views do too.
 */
function bindStateFields(env: Env, state: Value): void {
    state.fields.forEach((value: Value, key: string): void => {
        env.define(key, value)
    })
}

/** Write a value at a dotted path, creating the objects along the way. */
function assignPath(state: Value, path: string, value: Value): void {
    const segments = splitPath(path)
    const start = segments.start
    const holder = holderOf(state, segments.parts, start)
    if (holder !== undefined && segments.parts.length > start) {
        holder.set(segments.parts[segments.parts.length - 1], value)
    }
}

/** A dotted path, and where its first field-name segment begins. */
class PathSegments {
    readonly parts: string[]
    /** 1 when the path was written with a leading `state.`, else 0. */
    readonly start: int

    constructor(parts: string[], start: int) {
        this.parts = parts
        this.start = start
    }
}

function splitPath(path: string): PathSegments {
    const parts = path.split(".")
    // A leading `state.` is how the views spell it; the logic may too.
    const start = parts.length > 1 && parts[0] === "state" ? 1 : 0
    return new PathSegments(parts, start)
}

/**
 * The object the path's last segment is a field of, creating the objects along
 * the way — the same walk `assignPath` does, stopped one step short.
 */
function holderOf(state: Value, parts: string[], start: int): Value | undefined {
    let target = state
    for (let i = start; i < parts.length - 1; i++) {
        const existing = target.get(parts[i])
        if (existing === undefined || existing.kind !== ValueKind.ObjectValue) {
            const created = Value.ofObject()
            target.set(parts[i], created)
            target = created
        } else {
            target = existing
        }
    }
    return target
}

/**
 * Write one element: `cells[i] = ...`.
 *
 * The array is **copied** before the write. The state is shallow-copied once per
 * action, so its arrays are still the ones the previous state holds — writing
 * through them would edit the state the screen is showing, which is the one
 * thing an action must never do.
 *
 * A write that cannot be made is dropped rather than thrown, the way every other
 * operation in this evaluator answers what it can: the field has to already be
 * an array, and the index has to be an integer inside it. That is a narrower
 * rule than "create whatever is missing", and a deliberate one — a subscript
 * that silently grew the array would put a typo's row at the end of the screen
 * instead of nowhere.
 */
function assignElement(state: Value, path: string, index: Value, value: Value): void {
    const segments = splitPath(path)
    const start = segments.start
    if (segments.parts.length <= start) {
        return
    }
    const holder = holderOf(state, segments.parts, start)
    if (holder === undefined) {
        return
    }
    const name = segments.parts[segments.parts.length - 1]
    const existing = holder.get(name)
    if (existing === undefined || existing.kind !== ValueKind.ArrayValue) {
        return
    }
    if (index.kind !== ValueKind.IntValue) {
        return
    }
    const position = index.longValue.toInt()
    if (position < 0 || position >= existing.elements.length) {
        return
    }
    const copy = Value.ofArray()
    for (let i = 0; i < existing.elements.length; i++) {
        copy.push(existing.elements[i])
    }
    copy.elements[position] = value
    holder.set(name, copy)
}

/** Shallow copy of the state object: an action never mutates the state it read. */
function copyObject(source: Value): Value {
    const copy = Value.ofObject()
    source.fields.forEach((value: Value, key: string): void => {
        copy.set(key, value)
    })
    return copy
}
