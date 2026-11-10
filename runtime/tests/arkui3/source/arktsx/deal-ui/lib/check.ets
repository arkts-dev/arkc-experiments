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

// Semantic checks on a parsed view file.
//
// The parser is the compiler here: it rejects what will not parse, and the
// repair loop hands its message back to the model. That leaves a class of fault
// it cannot see, because the file is *valid* — a button that dispatches an
// action nothing implements, a figure read from a state field nothing ever
// sets. Both parse cleanly, render cleanly, and quietly do nothing. These are
// mechanical checks, so they are done mechanically: no model, no tokens, no
// chance of an invented finding.

import {
    ExprKind,
    LogicStatement,
    UiCall,
    UiExpr,
    ViewNode,
    ViewNodeKind,
    ViewProgram,
    simpleName,
} from "./ast"
import { builtinFunctionNames, isBuiltinFunction } from "./builtins"

/** How much a finding matters: an error is a screen that will not work. */
export enum CheckSeverity {
    /** The file parses, but something in it cannot do what it says. */
    ERROR = 0,
    /** Suspicious, or dead weight — worth reporting, not necessarily wrong. */
    WARNING = 1,
}

export class CheckFinding {
    readonly severity: CheckSeverity
    readonly message: string
    /**
     * Where the fault is, 1-based; 0 when the node it concerns keeps no position
     * (see the vault note on the `.dealui` AST). A finding that cannot say *where*
     * is only half a finding — the writer has to find the control themselves.
     */
    readonly line: int
    readonly column: int

    constructor(severity: CheckSeverity, message: string, line: int = 0, column: int = 0) {
        this.severity = severity
        this.message = message
        this.line = line
        this.column = column
    }

    /** `line 12, column 5`, or an admission that there is none. */
    where(): string {
        return this.line > 0 ? `line ${this.line}, column ${this.column}` : "position unknown"
    }
}

/** Whatever a view file can be faulted for, most serious first. */
export function checkViewProgram(program: ViewProgram): CheckFinding[] {
    const dispatched = new Map<string, UiCall>()
    const read = new Map<string, UiExpr>()
    const calls = new Map<string, CallSite>()
    for (let i = 0; i < program.views.length; i++) {
        collectView(program.views[i].body, dispatched, read, calls, 0, 0)
    }

    const findings: CheckFinding[] = []
    const logic = program.logic

    // 1. Every dispatched action must be implemented, or the control is inert.
    //    This is the fault that hides best: the file is valid, the button moves,
    //    and nothing happens.
    dispatched.forEach((call: UiCall, name: string): void => {
        if (logic.statementsFor(name) === undefined) {
            findings.push(new CheckFinding(CheckSeverity.ERROR,
                "action " + name + " is dispatched by a view but no \"update " + name +
                "\" block implements it — the control does nothing",
                call.line, call.column))
        }
    })

    // 2. Every implemented action should be reachable.
    logic.actions.forEach((statements: LogicStatement[], name: string): void => {
        // A block's own header position is not kept (only its statements are), so
        // a finding about a block points at its first statement when it has one.
        const first = statements.length > 0 ? statements[0] : undefined
        const line = first === undefined ? 0 : first.line
        const column = first === undefined ? 0 : first.column
        if (!dispatched.has(name)) {
            findings.push(new CheckFinding(CheckSeverity.WARNING,
                "the \"update " + name + "\" block is never dispatched — dead logic", line, column))
        }
        if (statements.length === 0) {
            findings.push(new CheckFinding(CheckSeverity.ERROR,
                "the \"update " + name + "\" block has no statements — dispatching it changes nothing",
                line, column))
        }
    })

    // 3. Every state path a view reads should be something the file sets.
    const written = writtenPaths(program)
    read.forEach((where: UiExpr, path: string): void => {
        if (!written.has(path)) {
            findings.push(new CheckFinding(CheckSeverity.WARNING,
                "the views read " + path + " but nothing initialises or writes it — it renders empty",
                where.line, where.column))
        }
    })

    // 4. Every call must name a function the language has.
    //
    //    This is the fault that reads as a language bug rather than a typo: an
    //    unknown call evaluates to nothing — an expression has no error channel —
    //    so `turn = nextTurn(turn)` assigns null, the next write assigns null
    //    again, and the screen says "null to play" while every line still looks
    //    right. Naming it here is what makes the mistake repairable.
    for (let i = 0; i < logic.initial.length; i++) {
        collectLogicCalls(logic.initial[i], calls)
    }
    logic.actions.forEach((statements: LogicStatement[], name: string): void => {
        for (let i = 0; i < statements.length; i++) {
            collectLogicCalls(statements[i], calls)
        }
    })
    calls.forEach((where: CallSite, name: string): void => {
        if (!isBuiltinFunction(name)) {
            findings.push(new CheckFinding(CheckSeverity.ERROR,
                "there is no function '" + name + "' — a call to it evaluates to nothing, so " +
                "whatever it assigns becomes null. The language's own functions are: " +
                builtinFunctionNames(),
                where.line, where.column))
        }
    })
    return findings
}

/**
 * One call written in the file, and where the thing holding it is.
 *
 * The call's own node keeps no position — see the note on the `.dealui` AST — so
 * this is the enclosing statement's (in a logic block) or the enclosing
 * component's (in a view), which is also the unit a writer edits.
 */
class CallSite {
    readonly line: int
    readonly column: int

    constructor(line: int, column: int) {
        this.line = line
        this.column = column
    }
}

/** Every state path the logic initialises or assigns. */
function writtenPaths(program: ViewProgram): Map<string, int> {
    const written = new Map<string, int>()
    const remember = (path: string): void => {
        const normalised = path.startsWith("state.") ? path.substring("state.".length) : path
        written.set(normalised, 1)
        // `orders` also makes `orders` readable as a prefix of nothing else; the
        // top segment is what a read of `orders` or `orders.length()` resolves to.
        const dot = normalised.indexOf(".")
        if (dot > 0) {
            written.set(normalised.substring(0, dot), 1)
        }
    }
    const statements = program.logic.initial
    for (let i = 0; i < statements.length; i++) {
        remember(statements[i].path)
    }
    program.logic.actions.forEach((list: LogicStatement[], name: string): void => {
        for (let i = 0; i < list.length; i++) {
            remember(list[i].path)
        }
    })
    return written
}

function collectView(body: ViewNode[], dispatched: Map<string, UiCall>, read: Map<string, UiExpr>,
    calls: Map<string, CallSite>, line: int, column: int): void {
    for (let i = 0; i < body.length; i++) {
        const node = body[i]
        if (node.kind === ViewNodeKind.Call) {
            const call = node.call
            if (call !== undefined) {
                collectCall(call, dispatched, read, calls)
            }
        } else if (node.kind === ViewNodeKind.When) {
            const when = node.whenNode
            if (when !== undefined) {
                collectExpr(when.condition, read, calls, line, column)
                collectView(when.thenBody, dispatched, read, calls, line, column)
                collectView(when.elseBody, dispatched, read, calls, line, column)
            }
        } else {
            const each = node.forEachNode
            if (each !== undefined) {
                collectExpr(each.sourcePath, read, calls, line, column)
                collectView(each.body, dispatched, read, calls, line, column)
            }
        }
    }
}

function collectCall(call: UiCall, dispatched: Map<string, UiCall>, read: Map<string, UiExpr>,
    calls: Map<string, CallSite>): void {
    for (let i = 0; i < call.arguments.length; i++) {
        const argument = call.arguments[i]
        const action = argument.action
        if (action !== undefined) {
            const name = simpleName(action.qualifiedName)
            if (dispatched.get(name) === undefined) {
                // The first dispatch is what a finding points at, and a view that
                // dispatches the same action twice needs one position, not two.
                dispatched.set(name, call)
            }
            for (let f = 0; f < action.fields.length; f++) {
                collectExpr(action.fields[f].value, read, calls, call.line, call.column)
            }
        }
        collectExpr(argument.value, read, calls, call.line, call.column)
    }
    collectView(call.body, dispatched, read, calls, call.line, call.column)
}

/** Record the state paths an expression reads. */
/** The same, over a logic block — including the bodies of its branches. */
function collectLogicCalls(statement: LogicStatement, calls: Map<string, CallSite>): void {
    // A call node keeps no position of its own, so the statement that holds it is
    // what a finding points at — and a statement is the unit a writer repairs.
    collectExpr(statement.value, new Map<string, UiExpr>(), calls, statement.line, statement.column)
    collectExpr(statement.condition, new Map<string, UiExpr>(), calls, statement.line, statement.column)
    for (let i = 0; i < statement.thenBody.length; i++) {
        collectLogicCalls(statement.thenBody[i], calls)
    }
    for (let i = 0; i < statement.elseBody.length; i++) {
        collectLogicCalls(statement.elseBody[i], calls)
    }
}

function collectExpr(expr: UiExpr | undefined, read: Map<string, UiExpr>, calls: Map<string, CallSite>,
    line: int, column: int): void {
    if (expr === undefined) {
        return
    }
    if (expr.kind === ExprKind.Call && calls.get(expr.path) === undefined) {
        calls.set(expr.path, new CallSite(line, column))
    }
    if (expr.path.startsWith("state.")) {
        // `state.plants` and `state.plants.length()` both depend on `plants`.
        const rest = expr.path.substring("state.".length)
        const dot = rest.indexOf(".")
        const field = dot > 0 ? rest.substring(0, dot) : rest
        if (read.get(field) === undefined) {
            read.set(field, expr)
        }
    }
    collectExpr(expr.left, read, calls, line, column)
    collectExpr(expr.right, read, calls, line, column)
    for (let i = 0; i < expr.elements.length; i++) {
        collectExpr(expr.elements[i], read, calls, line, column)
    }
}
