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

// Parser AST for the DEAL UI view language (the `.dealui` surface only).

/** One `path = expression` statement of a view's logic. */
/**
 * A view file's logic: the initial state, and one statement list per action.
 *
 * The file's `state { ... }` block fills [initial]; its `update Name { ... }`
 * blocks fill [actions].
 */
export class ViewLogic {
    /** The `state` block, applied in order to build the initial state. */
    initial: LogicStatement[] = []
    /** The `update <Name>` blocks, keyed by the action's simple name. */
    actions: Map<string, LogicStatement[]> = new Map<string, LogicStatement[]>()

    statementsFor(action: string): LogicStatement[] | undefined {
        return this.actions.get(action)
    }
}

/**
 * `ui.Button` / `app.AddItem` -> `AddItem`. A dispatch carries the simple name,
 * so it is what a logic block is keyed by and what a check reports.
 */
export function simpleName(qualified: string): string {
    const index = qualified.lastIndexOf(".")
    if (index < 0) {
        return qualified
    }
    return qualified.substring(index + 1)
}

export class ViewProgram {
    views: ViewDecl[] = []
    /**
     * The view's own logic, when it declares one. The player runs a generated
     * view against this instead of a fixed state, so a button that names an
     * action actually changes something.
     */
    logic: ViewLogic = new ViewLogic()
}

export class ViewParam {
    name: string = ""
    typeName: string = ""
}

export class ViewDecl {
    /** Where this was written: line 1-based, column 1-based. 0 means unstamped. */
    line: int = 0
    column: int = 0
    name: string = ""
    params: ViewParam[] = []
    body: ViewNode[] = []
}

export enum ViewNodeKind {
    Call,
    When,
    ForEach,
}

export class ViewNode {
    /** Where this was written: line 1-based, column 1-based. 0 means unstamped. */
    line: int = 0
    column: int = 0
    kind: ViewNodeKind = ViewNodeKind.Call
    call: UiCall | undefined = undefined
    whenNode: WhenNode | undefined = undefined
    forEachNode: ForEachNode | undefined = undefined
}

export class UiCall {
    /** Where this was written: line 1-based, column 1-based. 0 means unstamped. */
    line: int = 0
    column: int = 0
    qualifiedName: string = ""
    arguments: NamedArgument[] = []
    body: ViewNode[] = []
}

export class NamedArgument {
    /** Where this was written: line 1-based, column 1-based. 0 means unstamped. */
    line: int = 0
    column: int = 0
    name: string = ""
    value: UiExpr | undefined = undefined
    action: ActionLiteral | undefined = undefined
}

export class WhenNode {
    /** Where this was written: line 1-based, column 1-based. 0 means unstamped. */
    line: int = 0
    column: int = 0
    condition: UiExpr | undefined = undefined
    thenBody: ViewNode[] = []
    elseBody: ViewNode[] = []
}

export class ForEachNode {
    /** Where this was written: line 1-based, column 1-based. 0 means unstamped. */
    line: int = 0
    column: int = 0
    sourcePath: UiExpr | undefined = undefined
    itemName: string = ""
    itemType: string = ""
    keyPath: UiExpr | undefined = undefined
    body: ViewNode[] = []
}

export class ActionLiteral {
    /** Where this was written: line 1-based, column 1-based. 0 means unstamped. */
    line: int = 0
    column: int = 0
    qualifiedName: string = ""
    fields: ActionField[] = []
}

export class ActionField {
    /** Where this was written: line 1-based, column 1-based. 0 means unstamped. */
    line: int = 0
    column: int = 0
    name: string = ""
    value: UiExpr | undefined = undefined
}

export enum ExprKind {
    Null,
    Bool,
    IntValue,
    DoubleValue,
    StringValue,
    Path,
    Has,
    /** `path.length()` — element count of a list, or characters of a string. */
    Length,
    /** `append(list, value)` — a new list with the value at the end. Logic only. */
    Append,
    /** `remove(list, key)` — a new list without the element whose id is the key. Logic only. */
    Remove,
    /** `[a, b, c]` — an array literal. */
    ArrayLiteral,
    /** `{ name: expr, ... }` — a record literal. Logic only. */
    ObjectLiteral,
    /** `` `a ${x} b` `` — a string with interpolated expressions. */
    TemplateLiteral,
    /** `xs[i]` — the element at an index. Reading only: nothing here writes one. */
    Index,
    /** `name(arg, ...)` — one of the language's built-in functions. */
    Call,
    Not,
    Negate,
    Add,
    Sub,
    Mul,
    Div,
    Mod,
    Less,
    LessEq,
    Greater,
    GreaterEq,
    Equal,
    NotEqual,
    And,
    Or,
}

export class UiExpr {
    /** Where this was written: line 1-based, column 1-based. 0 means unstamped. */
    line: int = 0
    column: int = 0
    kind: ExprKind = ExprKind.Null
    booleanValue: boolean = false
    intValue: long = 0
    doubleValue: double = 0
    stringValue: string = ""
    path: string = ""
    left: UiExpr | undefined = undefined
    right: UiExpr | undefined = undefined
    elements: UiExpr[] = []
    /** Field names of an [ExprKind.ObjectLiteral], paired with [elements]. */
    keys: string[] = []
    /**
     * Literal segments of an [ExprKind.TemplateLiteral]: `n` interpolations
     * leave `n + 1` segments, so `` `a${x}b` `` is `["a", "b"]` with one
     * element. An [ExprKind.Call] keeps its function name in [path].
     */
    texts: string[] = []
}

/** Whether a [LogicStatement] writes a path or branches. */
export enum LogicStatementKind {
    Assign,
    If,
}

/** One statement of a `state` or `update` block. */
export class LogicStatement {
    /** Where this was written: line 1-based, column 1-based. 0 means unstamped. */
    line: int = 0
    column: int = 0
    kind: LogicStatementKind = LogicStatementKind.Assign
    /** [Assign] only: the path written. */
    path: string = ""
    /**
     * [Assign] only: the subscript the path was written with, for
     * `cells[i] = ...`. Undefined writes the field itself, which is what a
     * plain `total = 0` does.
     */
    index: UiExpr | undefined = undefined
    /** [Assign] only: the value written. */
    value: UiExpr = new UiExpr()
    /** [If] only: the condition, and the two bodies. */
    condition: UiExpr = new UiExpr()
    thenBody: LogicStatement[] = []
    elseBody: LogicStatement[] = []
}
