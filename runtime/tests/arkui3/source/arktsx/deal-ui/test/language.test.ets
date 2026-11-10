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

// Semantics of the expression language, taken from the DEAL language's own
// conformance suite (`../deal/test/conformance/backend-runtime/`). DEAL UI's
// views and its logic blocks share one parser and one evaluator, so a rule
// pinned here holds for both.
//
// Each suite names the DEAL case it is drawn from. Cases that DEAL defines in
// terms of a 32-bit runtime error model (int32 overflow, E8004/E8005) have no
// counterpart here — this language has int64 and no error channel — and the
// divergences are asserted explicitly rather than left implicit.

import { Assert, suite, test } from "@koalaui/harness"
import {
    parseDealUi,
    parseDealUiExpr,
    evaluateExpression,
    applyViewAction,
    evaluateProgram,
    initialStateFrom,
    checkViewProgram,
    isBuiltinFunction,
    CheckSeverity,
    RenderNode,
    Env,
    Value,
    ValueKind,
} from "../lib/index"

/** Evaluates a bare expression against an empty scope. */
function evalExpr(source: string): Value {
    return evaluateExpression(parseDealUiExpr(source), new Env(undefined))
}

/** Evaluates an expression with `state` bound, so paths resolve. */
function evalWithState(source: string, state: Value): Value {
    const env = new Env(undefined)
    env.define("state", state)
    return evaluateExpression(parseDealUiExpr(source), env)
}

function intOf(source: string): long {
    return evalExpr(source).longValue
}

function boolOf(source: string): boolean {
    return evalExpr(source).asBool()
}


/** A dispatcher that records nothing; the tests that care pass their own. */
function noopDispatch(name: string, fields: Value): void {}

/** The resolved prop of a component, or undefined when it is absent. */
function propOf(nodes: RenderNode[], component: string, name: string): ((payload: Value | undefined) => void) | undefined {
    for (let i = 0; i < nodes.length; i++) {
        const node = nodes[i]
        if (node.component === component) {
            for (let j = 0; j < node.props.length; j++) {
                if (node.props[j].name === name) {
                    return node.props[j].invoke
                }
            }
        }
        const nested = propOf(node.children, component, name)
        if (nested !== undefined) {
            return nested
        }
    }
    return undefined
}

/** The view whose logic exercises branches. */
const BRANCH_VIEW = `
// @ui-root
export view Counter(state: app.CounterState): View {
  ui.Column(spacing: ui.spaceMd) {
    ui.IntText(value: state.total)
    ui.Text(value: state.label)
  }
}

state {
  total = 0
  label = ""
  log = []
  last = 0
}

update Bump {
  if (total < 3) {
    total = total + 1
  } else {
    total = 0
  }
}

update Grade {
  if (payload < 60) {
    label = "fail"
  } else if (payload < 90) {
    label = "pass"
  } else {
    label = "distinction"
  }
}

update Record {
  log = append(log, total)
  if (total > 0) {
    last = total
  }
}
`

/** A view handed a handler, and a view whose button names its own action. */
const HANDLER_VIEW = `
view Row(label: string, onPick: Action): View {
  ui.Button(text: label, onClick: onPick)
}

// @ui-root
export view Home(state: app.HomeState): View {
  ui.Column(spacing: ui.spaceMd) {
    Row(label: "one", onPick: action app.Picked {})
    ui.TaskButton(text: "own", onClick: action app.Own {})
  }
}
`

/** A list edited in place, the way a row's button edits its own record. */
/** A board written the way it reads: `replace(cells, i, mark)`. */
const SLOTS_VIEW = `
// @ui-root
export view Slots(state: app.SlotsState): View {
  ui.Text(value: "slots")
}

state {
  cells = ["", "", "", "", "", "", "", "", ""]
  turn = "X"
}

update Play {
  cells = replace(cells, payload, turn)
  if (turn === "X") {
    turn = "O"
  } else {
    turn = "X"
  }
}
`

/** A fixed-size board: the one shape `replace` cannot express. */
const BOARD_VIEW = `
// @ui-root
export view Board(state: app.BoardState): View {
  ui.Text(value: "board")
}

state {
  cells = ["", "", "", "", "", "", "", "", ""]
  turn = "X"
  total = 0
}

update Play {
  cells[payload] = turn
  turn = "O"
}

update Mark {
  turn = "O"
  cells[payload + 1] = turn
}

update NotAList {
  total[payload] = 1
}
`

const REPLACE_VIEW = `
// @ui-root
export view Cats(state: app.CatState): View {
  ui.Text(value: "cats")
}

state {
  cats = []
}

update Add {
  cats = append(cats, { id: "cat-" + payload, name: payload, feedCount: 0 })
}

update Feed {
  cats = replace(cats, payload, { id: payload, name: "happy", feedCount: 1 })
}
`

export function main(): void {
    // DEAL: arithmetic/int32-div-rem-boundaries — "Signed division truncates
    // toward zero". The remainder follows the dividend, as in C.
    suite("integer division and remainder truncate toward zero") {
        test("division truncates toward zero, not toward negative infinity") {
            Assert.equal(intOf("5 / 2"), 2)
            Assert.equal(intOf("-5 / 2"), -2)
        }

        test("the remainder takes the sign of the dividend") {
            Assert.equal(intOf("-5 % 2"), -1)
            Assert.equal(intOf("5 % -2"), 1)
            Assert.equal(intOf("5 % 3"), 2)
        }

        test("int arithmetic stays int, so it never loses precision to a double") {
            Assert.isTrue(evalExpr("5 / 2").kind === ValueKind.IntValue)
            Assert.isTrue(evalExpr("7 - 2").kind === ValueKind.IntValue)
            Assert.isTrue(evalExpr("3 * 4").kind === ValueKind.IntValue)
            Assert.isTrue(evalExpr("1 + 2").kind === ValueKind.IntValue)
            Assert.equal(intOf("1000000000000 * 3"), 3000000000000)
        }

        test("negation preserves the int kind") {
            Assert.isTrue(evalExpr("-7").kind === ValueKind.IntValue)
            Assert.equal(intOf("-7"), -7)
            Assert.equal(evalExpr("-0.5").doubleValue, -0.5)
        }
    }

    // DEAL: arithmetic — a double operand makes the operation a double one.
    suite("double arithmetic") {
        test("a double operand yields a double result") {
            Assert.equal(evalExpr("5.0 / 2.0").doubleValue, 2.5)
            Assert.equal(evalExpr("1 + 0.5").doubleValue, 1.5)
            Assert.isTrue(evalExpr("5.0 / 2").kind === ValueKind.DoubleValue)
        }
    }

    // DEAL: equality/number-nan-equality — numbers compare by value across the
    // int/double split. (DEAL's NaN arm has no counterpart: this language has no
    // NaN literal.)
    suite("equality compares by value") {
        test("integers and doubles compare across their kinds") {
            Assert.equal(boolOf("1 === 1"), true)
            Assert.equal(boolOf("1 === 2"), false)
            Assert.equal(boolOf("1 !== 2"), true)
            Assert.equal(boolOf("1 === 1.0"), true)
        }

        test("strings and booleans compare by value") {
            Assert.equal(boolOf("\"a\" === \"a\""), true)
            Assert.equal(boolOf("\"a\" === \"b\""), false)
            Assert.equal(boolOf("true === true"), true)
            Assert.equal(boolOf("true === false"), false)
        }
    }

    suite("comparison") {
        test("orders integers and doubles alike") {
            Assert.equal(boolOf("1 < 2"), true)
            Assert.equal(boolOf("2 <= 2"), true)
            Assert.equal(boolOf("3 > 2"), true)
            Assert.equal(boolOf("3 >= 4"), false)
            Assert.equal(boolOf("1.5 < 2"), true)
            Assert.equal(boolOf("-1 < 0"), true)
        }

        // Spec, Equality semantics: "Strings compare by Unicode scalar-value
        // sequence", and the relational operators are defined for string vs
        // string. Ordinals are compared, not lengths or contents.
        test("orders strings by Unicode scalar value") {
            Assert.equal(boolOf("\"a\" < \"b\""), true)
            Assert.equal(boolOf("\"b\" < \"a\""), false)
            Assert.equal(boolOf("\"abc\" < \"abd\""), true)
            Assert.equal(boolOf("\"abc\" < \"ab\""), false)
            Assert.equal(boolOf("\"Z\" < \"a\""), true)
            Assert.equal(boolOf("\"\" < \"a\""), true)
            Assert.equal(boolOf("\"abc\" <= \"abc\""), true)
        }

        test("an astral character orders above U+E000, as its scalar value requires") {
            // U+10000 is D800 DC00 in UTF-16, so a code-unit comparison would
            // wrongly place it below U+E000.
            Assert.equal(boolOf("\"\\u{10000}\" > \"\\uE000\""), true)
            Assert.equal(boolOf("\"\\uE000\" < \"\\u{10000}\""), true)
        }

        // Spec, Relational operators: "< <= > >= are valid only for int vs int,
        // number vs number, string vs string". A pair outside those has no
        // ordering, so no relational operator on it holds.
        test("a pair with no ordering makes every relational operator false") {
            Assert.equal(boolOf("\"a\" < 1"), false)
            Assert.equal(boolOf("\"a\" > 1"), false)
            Assert.equal(boolOf("1 < \"a\""), false)
            Assert.equal(boolOf("true < false"), false)
            Assert.equal(boolOf("true > false"), false)
            Assert.equal(boolOf("true <= true"), false)
            Assert.equal(boolOf("true >= true"), false)
        }
    }

    suite("boolean operators") {
        test("&& and || combine, ! negates") {
            Assert.equal(boolOf("true && false"), false)
            Assert.equal(boolOf("true || false"), true)
            Assert.equal(boolOf("!true"), false)
            Assert.equal(boolOf("!false"), true)
        }

        test("comparisons compose with the boolean operators") {
            Assert.equal(boolOf("1 < 2 && 2 < 3"), true)
            Assert.equal(boolOf("1 > 2 || 2 < 3"), true)
            Assert.equal(boolOf("!(1 < 2)"), false)
        }

        // Spec, operational semantics: "4. Short-circuit && and ||". The
        // operands here are chosen so that an eager evaluator would still reach
        // the same value — a path that reads as null and a division that reads
        // as null rather than raising — so what these pin is the value rule,
        // not the operational one. The operational guarantee is that the right
        // operand is not evaluated once the left has decided; it has no
        // observable form while expressions stay free of side effects.
        test("the left operand decides && and || on its own") {
            Assert.equal(boolOf("false && true"), false)
            Assert.equal(boolOf("true && false"), false)
            Assert.equal(boolOf("true || false"), true)
            Assert.equal(boolOf("false || true"), true)
            Assert.equal(boolOf("false && 1 / 0 === 0"), false)
            Assert.equal(boolOf("true || 1 / 0 === 0"), true)
        }
    }

    suite("strings") {
        test("+ concatenates when either side is a string") {
            Assert.equal(evalExpr("\"a\" + \"b\"").stringValue, "ab")
            Assert.equal(evalExpr("\"n=\" + 7").stringValue, "n=7")
            Assert.equal(evalExpr("1 + \"x\"").stringValue, "1x")
        }

        test("a string operand makes the result a string, never a number") {
            Assert.isTrue(evalExpr("\"a\" + \"b\"").kind === ValueKind.StringValue)
            Assert.isTrue(evalExpr("\"1\" + 2").kind === ValueKind.StringValue)
        }
    }

    suite("paths, has() and length()") {
        test("a bound path reads through, an unbound one reads as null") {
            const state = Value.ofObject()
            state.set("title", Value.ofString("Gallery"))
            Assert.equal(evalWithState("state.title", state).stringValue, "Gallery")
            Assert.isTrue(evalWithState("state.missing", state).kind === ValueKind.Null)
        }

        test("has() distinguishes a present field from an absent one") {
            const state = Value.ofObject()
            state.set("title", Value.ofString("Gallery"))
            Assert.equal(evalWithState("has(state.title)", state).asBool(), true)
            Assert.equal(evalWithState("has(state.missing)", state).asBool(), false)
        }

        test("length() counts list elements and string characters") {
            const items = Value.ofArray()
            items.push(Value.ofInt(1))
            items.push(Value.ofInt(2))
            const state = Value.ofObject()
            state.set("items", items)
            state.set("word", Value.ofString("abcd"))
            Assert.equal(evalWithState("state.items.length()", state).longValue, 2)
            Assert.equal(evalWithState("state.word.length()", state).longValue, 4)
        }
    }

    // DEAL: arrays — a list value is replaced, never mutated in place. DEAL's
    // `array-alias-mutation` case pins the opposite for a mutable runtime; here
    // append/remove are pure, so an alias cannot observe the change.
    suite("append and remove are pure, not in-place") {
        test("append returns a longer list and leaves the original alone") {
            const items = Value.ofArray()
            items.push(Value.ofInt(1))
            const state = Value.ofObject()
            state.set("items", items)
            const grown = evalWithState("append(state.items, 2)", state)
            Assert.equal(grown.elements.length, 2)
            Assert.equal(items.elements.length, 1)
        }

        test("remove drops the record whose id is the key, and leaves the original alone") {
            const first = Value.ofObject()
            first.set("id", Value.ofInt(1))
            const second = Value.ofObject()
            second.set("id", Value.ofInt(2))
            const items = Value.ofArray()
            items.push(first)
            items.push(second)
            const state = Value.ofObject()
            state.set("items", items)

            const key = Value.ofObject()
            key.set("id", Value.ofInt(1))
            const env = new Env(undefined)
            env.define("state", state)
            env.define("payload", key)
            const kept = evaluateExpression(parseDealUiExpr("remove(state.items, payload)"), env)
            Assert.equal(kept.elements.length, 1)
            Assert.equal(kept.elements[0].get("id")?.longValue, 2)
            Assert.equal(items.elements.length, 2)
        }

        test("remove also accepts a bare id as the key") {
            const first = Value.ofObject()
            first.set("id", Value.ofInt(1))
            const items = Value.ofArray()
            items.push(first)
            const state = Value.ofObject()
            state.set("items", items)
            Assert.equal(evalWithState("remove(state.items, 1)", state).elements.length, 0)
        }
    }

    // DEAL: lexical-syntax/ls-029 … ls-032 — the precedence tower and
    // associativity. This language parses with the same tower
    // (or > and > equality > relational > additive > multiplicative > unary),
    // so the same bindings must fall out.
    suite("operator precedence and associativity") {
        test("additive binds more tightly than relational (ls-029)") {
            Assert.equal(boolOf("1 + 2 < 4"), true)
            Assert.equal(boolOf("1 + 4 < 4"), false)
        }

        test("relational binds more tightly than equality (ls-030)") {
            Assert.equal(boolOf("1 < 2 === true"), true)
            Assert.equal(boolOf("1 < 2 === false"), false)
        }

        test("equality binds more tightly than logical and (ls-031)") {
            Assert.equal(boolOf("1 === 2 && true"), false)
            Assert.equal(boolOf("1 === 1 && true"), true)
        }

        test("multiplicative operators associate to the left (ls-032)") {
            Assert.equal(intOf("20 / 5 * 2"), 8)
            Assert.equal(intOf("20 / 5 / 2"), 2)
            Assert.equal(intOf("2 * 3 + 4"), 10)
        }

        test("a parenthesised group overrides the tower") {
            Assert.equal(intOf("(2 + 3) * 4"), 20)
            Assert.equal(boolOf("(1 < 2) === true"), true)
        }
    }

    // DEAL: equality/reference-identity-composite and
    // equality/table-reference-identity — a mutable composite is equal only to
    // itself, never to a distinct composite holding the same content.
    suite("records and lists compare by reference identity") {
        test("a record is equal to itself and to its alias, not to a copy") {
            const a = Value.ofObject()
            a.set("x", Value.ofInt(1))
            const b = Value.ofObject()
            b.set("x", Value.ofInt(1))
            const alias = a

            const env = new Env(undefined)
            env.define("a", a)
            env.define("b", b)
            env.define("alias", alias)
            Assert.equal(evaluateExpression(parseDealUiExpr("a === alias"), env).asBool(), true)
            Assert.equal(evaluateExpression(parseDealUiExpr("a === b"), env).asBool(), false)
            Assert.equal(evaluateExpression(parseDealUiExpr("a !== b"), env).asBool(), true)
        }

        test("a list is equal to itself, not to a distinct list of the same length") {
            const first = Value.ofArray()
            first.push(Value.ofInt(1))
            const second = Value.ofArray()
            second.push(Value.ofInt(1))

            const env = new Env(undefined)
            env.define("first", first)
            env.define("second", second)
            env.define("same", first)
            Assert.equal(evaluateExpression(parseDealUiExpr("first === same"), env).asBool(), true)
            Assert.equal(evaluateExpression(parseDealUiExpr("first === second"), env).asBool(), false)
        }

        test("a record never equals a scalar, whichever side it is on") {
            const a = Value.ofObject()
            a.set("x", Value.ofInt(1))
            const env = new Env(undefined)
            env.define("a", a)
            Assert.equal(evaluateExpression(parseDealUiExpr("a === 0"), env).asBool(), false)
            Assert.equal(evaluateExpression(parseDealUiExpr("0 === a"), env).asBool(), false)
        }
    }


    // DEAL: templates/template-basic, template-empty, template-multi — a
    // backtick string with `${...}` holes.
    suite("template literals") {
        test("a hole is filled from the scope") {
            const env = new Env(undefined)
            env.define("name", Value.ofString("World"))
            Assert.equal(evaluateExpression(parseDealUiExpr("`Hello, ${name}!`"), env).stringValue,
                "Hello, World!")
        }

        test("text with no holes is the text, including an empty one") {
            Assert.equal(evalExpr("`plain`").stringValue, "plain")
            Assert.equal(evalExpr("``").stringValue, "")
        }

        test("several holes keep the text between them") {
            const env = new Env(undefined)
            env.define("a", Value.ofString("x"))
            env.define("b", Value.ofString("y"))
            Assert.equal(evaluateExpression(parseDealUiExpr("`[${a}][${b}]`"), env).stringValue, "[x][y]")
            Assert.equal(evaluateExpression(parseDealUiExpr("`${a}-${b}-`"), env).stringValue, "x-y-")
        }

        test("an expression, not just a name, fills a hole") {
            const state = Value.ofObject()
            state.set("count", Value.ofInt(3))
            Assert.equal(evalWithState("`n=${state.count + 1}`", state).stringValue, "n=4")
        }

        // DEAL requires a string in a hole and has no conversion to make one, so
        // a number could not be written at all. This language formats a hole the
        // way `+` formats an operand — the same adaptation that makes
        // "Total: " + state.total work.
        test("a hole formats a number, which DEAL's own rule leaves unrenderable") {
            Assert.equal(evalExpr("`n=${5}`").stringValue, "n=5")
            // int / int is integer division, so the hole shows a whole number
            // here and a fraction only when a double is involved.
            Assert.equal(evalExpr("`n=${1 / 4}`").stringValue, "n=0")
            Assert.equal(evalExpr("`n=${1.0 / 4.0}`").stringValue, "n=0.25")
        }
    }

    // DEAL: arrays/index-read, index-negative-read, index-oob.
    suite("indexing") {
        test("reads the element at an index") {
            Assert.equal(intOf("[10, 20, 30][0]"), 10)
            Assert.equal(intOf("[10, 20, 30][2]"), 30)
        }

        test("an index may be an expression, and nesting reads left to right") {
            Assert.equal(intOf("[10, 20, 30][1 + 1]"), 30)
            Assert.equal(intOf("[[1, 2], [3, 4]][1][0]"), 3)
        }

        test("an index out of range reads as nothing, not an E8001 error") {
            Assert.isTrue(evalExpr("[1, 2, 3][99]").kind === ValueKind.Null)
            Assert.isTrue(evalExpr("[1, 2, 3][-1]").kind === ValueKind.Null)
            Assert.isTrue(evalExpr("[][0]").kind === ValueKind.Null)
        }

        test("indexing something that is not a list reads as nothing") {
            Assert.isTrue(evalExpr("5[0]").kind === ValueKind.Null)
        }
    }

    // DEAL: runtime/int-convert, int-convert-fraction, int-convert-null.
    suite("numeric conversions") {
        test("int() truncates toward zero") {
            Assert.equal(intOf("int(3.0)"), 3)
            Assert.equal(intOf("int(3.9)"), 3)
            Assert.equal(intOf("int(-3.9)"), -3)
            Assert.isTrue(evalExpr("int(3.9)").kind === ValueKind.IntValue)
        }

        test("number() keeps a number and widens an int") {
            Assert.equal(evalExpr("number(3.5)").doubleValue, 3.5)
            Assert.equal(evalExpr("number(3)").doubleValue, 3.0)
            Assert.isTrue(evalExpr("number(3)").kind === ValueKind.DoubleValue)
        }

        test("converting something that is not a number reads as nothing") {
            Assert.isTrue(evalExpr("int(\"x\")").kind === ValueKind.Null)
            Assert.isTrue(evalExpr("int(null)").kind === ValueKind.Null)
        }

        test("rounding helpers") {
            Assert.equal(evalExpr("floor(3.7)").doubleValue, 3.0)
            Assert.equal(evalExpr("ceil(3.2)").doubleValue, 4.0)
            Assert.equal(evalExpr("round(3.5)").doubleValue, 4.0)
            Assert.equal(intOf("abs(-7)"), 7)
        }
    }

    // DEAL: stdlib/string/substring-unicode, string-length-unicode-scalar,
    // search-helpers, transform-helpers. Positions and counts are Unicode scalar
    // values, not UTF-16 units.
    suite("string functions") {
        test("length counts Unicode scalar values") {
            // a, e-acute, CJK, emoji, b — five scalars, seven UTF-16 units
            const state = Value.ofObject()
            state.set("s", Value.ofString("a\u00E9\u4E2D\u{1F600}b"))
            Assert.equal(evalWithState("length(state.s)", state).longValue, 5)
            Assert.equal(evalWithState("state.s.length", state).longValue, 5)
        }

        test("substring positions are scalar positions") {
            const state = Value.ofObject()
            state.set("s", Value.ofString("a\u00E9\u4E2D\u{1F600}b"))
            Assert.equal(evalWithState("substring(state.s, 0, 1)", state).stringValue, "a")
            Assert.equal(evalWithState("substring(state.s, 1, 2)", state).stringValue, "\u00E9")
            Assert.equal(evalWithState("substring(state.s, 0, 5)", state).stringValue,
                "a\u00E9\u4E2D\u{1F600}b")
        }

        test("search helpers") {
            const state = Value.ofObject()
            state.set("s", Value.ofString("Lease renewed"))
            Assert.equal(evalWithState("contains(state.s, \"new\")", state).asBool(), true)
            Assert.equal(evalWithState("startsWith(state.s, \"Lease\")", state).asBool(), true)
            Assert.equal(evalWithState("endsWith(state.s, \"renewed\")", state).asBool(), true)
            Assert.equal(evalWithState("contains(state.s, \"zzz\")", state).asBool(), false)
        }

        test("transform helpers") {
            Assert.equal(evalExpr("trim(\"  x  \")").stringValue, "x")
            Assert.equal(evalExpr("replace(\"a-b\", \"-\", \"+\")").stringValue, "a+b")
            const parts = evalExpr("split(\"a,b,c\", \",\")")
            Assert.equal(parts.elements.length, 3)
            Assert.equal(parts.elements[1].stringValue, "b")
        }

        test("a helper called on something that is not a string reads as nothing") {
            Assert.isTrue(evalExpr("substring(5, 0, 1)").kind === ValueKind.Null)
            Assert.isTrue(evalExpr("trim(5)").kind === ValueKind.Null)
        }
    }

    // DEAL: control-flow/if-else — an action branches rather than only accumulating.
    suite("branches in a logic block") {
        test("the taken branch runs and the other does not") {
            const logic = parseDealUi(BRANCH_VIEW).logic
            const state = initialStateFrom(logic)
            Assert.equal(state.get("total")?.longValue, 0)

            const once = applyViewAction(logic, state, "Bump", undefined)
            Assert.equal(once.get("total")?.longValue, 1)

            // The guard is `total < 3`, so the fourth press resets to 0.
            const two = applyViewAction(logic, once, "Bump", undefined)
            const three = applyViewAction(logic, two, "Bump", undefined)
            Assert.equal(three.get("total")?.longValue, 3)
            const four = applyViewAction(logic, three, "Bump", undefined)
            Assert.equal(four.get("total")?.longValue, 0)
        }

        test("else if picks the middle branch") {
            const logic = parseDealUi(BRANCH_VIEW).logic
            const state = initialStateFrom(logic)
            Assert.equal(applyViewAction(logic, state, "Grade", Value.ofInt(55)).get("label")?.stringValue, "fail")
            Assert.equal(applyViewAction(logic, state, "Grade", Value.ofInt(75)).get("label")?.stringValue, "pass")
            Assert.equal(applyViewAction(logic, state, "Grade", Value.ofInt(95)).get("label")?.stringValue, "distinction")
        }

        test("a branch sees what an earlier statement wrote") {
            const logic = parseDealUi(BRANCH_VIEW).logic
            const state = initialStateFrom(logic)
            const bumped = applyViewAction(logic, state, "Bump", undefined)
            const logged = applyViewAction(logic, bumped, "Record", undefined)
            Assert.equal(logged.get("log")?.elements.length, 1)
            Assert.equal(logged.get("last")?.longValue, 1)
        }
    }


    // A view may be handed a handler, and pass it to a component unchanged. The
    // alternative — each row hardcoding its own action — makes a reusable row
    // impossible and silently drops the argument.
    suite("a view can be handed an action") {
        test("an action argument binds, and reaches a component's onClick") {
            const program = parseDealUi(HANDLER_VIEW)
            const nodes = evaluateProgram(program, "Home", Value.ofObject(), noopDispatch)
            // The row's button carries the handler the row was given.
            Assert.isTrue(propOf(nodes, "Button", "onClick") !== undefined)
        }

        test("invoking it dispatches the action the caller named") {
            const program = parseDealUi(HANDLER_VIEW)
            const fired: string[] = []
            const nodes = evaluateProgram(program, "Home", Value.ofObject(),
                (name: string, fields: Value): void => { fired.push(name) })
            const handler = propOf(nodes, "Button", "onClick")
            Assert.isTrue(handler !== undefined)
            handler!(undefined)
            Assert.equal(fired.length, 1)
            Assert.equal(fired[0], "Picked")
        }

        test("a view that hardcodes its own action still works") {
            const program = parseDealUi(HANDLER_VIEW)
            const fired: string[] = []
            const nodes = evaluateProgram(program, "Home", Value.ofObject(),
                (name: string, fields: Value): void => { fired.push(name) })
            const own = propOf(nodes, "TaskButton", "onClick")
            Assert.isTrue(own !== undefined)
            own!(undefined)
            Assert.equal(fired[0], "Own")
        }
    }


    // The common way to edit one record: substitute in place, keeping its
    // position. remove-then-append also works but moves the row to the end.
    suite("replace edits a record where it stands") {
        test("the record whose key matches is substituted, in place") {
            const logic = parseDealUi(REPLACE_VIEW).logic
            const state = initialStateFrom(logic)
            const happy = applyViewAction(logic, state, "Add", Value.ofString("happy"))
            const sad = applyViewAction(logic, happy, "Add", Value.ofString("sad"))
            Assert.equal(sad.get("cats")?.elements.length, 2)
            Assert.equal(sad.get("cats")?.elements[0].get("name")?.stringValue, "happy")
            Assert.equal(sad.get("cats")?.elements[1].get("name")?.stringValue, "sad")

            // Feeding the FIRST cat leaves it first: the list does not reorder.
            const fed = applyViewAction(logic, sad, "Feed", Value.ofString("cat-happy"))
            Assert.equal(fed.get("cats")?.elements.length, 2)
            Assert.equal(fed.get("cats")?.elements[0].get("name")?.stringValue, "happy")
            Assert.equal(fed.get("cats")?.elements[0].get("feedCount")?.longValue, 1)
            Assert.equal(fed.get("cats")?.elements[1].get("name")?.stringValue, "sad")
            Assert.equal(fed.get("cats")?.elements[1].get("feedCount")?.longValue, 0)
        }

        test("a key that matches nothing leaves the list alone") {
            const logic = parseDealUi(REPLACE_VIEW).logic
            const state = initialStateFrom(logic)
            const one = applyViewAction(logic, state, "Add", Value.ofString("happy"))
            const missed = applyViewAction(logic, one, "Feed", Value.ofString("nobody"))
            Assert.equal(missed.get("cats")?.elements.length, 1)
            Assert.equal(missed.get("cats")?.elements[0].get("feedCount")?.longValue, 0)
        }

        test("the list it read is not touched") {
            const logic = parseDealUi(REPLACE_VIEW).logic
            const state = initialStateFrom(logic)
            const one = applyViewAction(logic, state, "Add", Value.ofString("happy"))
            applyViewAction(logic, one, "Feed", Value.ofString("cat-happy"))
            Assert.equal(one.get("cats")?.elements[0].get("feedCount")?.longValue, 0)
        }

        test("a string still replaces every occurrence of a part") {
            Assert.equal(evalExpr("replace(\"a-b-b\", \"b\", \"c\")").stringValue, "a-c-c")
        }

        // A list of scalars has no ids to match, so an integer key names the
        // slot. Without this a board fills from the left however it is played:
        // the key fell through to a value comparison, and every element that was
        // an empty string compared equal to it.
        test("an integer key names the slot in a list of scalars") {
            const logic = parseDealUi(SLOTS_VIEW).logic
            const state = initialStateFrom(logic)
            const played = applyViewAction(logic, state, "Play", Value.ofInt(5))
            Assert.equal(played.get("cells")?.elements.length, 9)
            Assert.equal(played.get("cells")?.elements[5].stringValue, "X")
            Assert.equal(played.get("cells")?.elements[0].stringValue, "")
        }

        test("a later move goes where it is asked, not to the first free slot") {
            const logic = parseDealUi(SLOTS_VIEW).logic
            const state = initialStateFrom(logic)
            const first = applyViewAction(logic, state, "Play", Value.ofInt(5))
            const second = applyViewAction(logic, first, "Play", Value.ofInt(2))
            Assert.equal(second.get("cells")?.elements[5].stringValue, "X")
            Assert.equal(second.get("cells")?.elements[2].stringValue, "O")
            Assert.equal(second.get("cells")?.elements[0].stringValue, "")
        }

        test("a record is still named by its id, not by its position") {
            const logic = parseDealUi(REPLACE_VIEW).logic
            const state = initialStateFrom(logic)
            const one = applyViewAction(logic, state, "Add", Value.ofString("happy"))
            const two = applyViewAction(logic, one, "Add", Value.ofString("sad"))
            // The id match is tried first, so naming the *second* cat leaves the
            // first alone — which is the whole reason the id pass exists.
            const fed = applyViewAction(logic, two, "Feed", Value.ofString("cat-sad"))
            Assert.equal(fed.get("cats")?.elements[0].get("feedCount")?.longValue, 0)
            Assert.equal(fed.get("cats")?.elements[1].get("feedCount")?.longValue, 1)
        }
    }

    // `replace` is keyed: it substitutes the record whose id matches, which is
    // the right operation for a list of records and the wrong one for a fixed
    // board, where a cell *is* its position. `cells[i] = ...` is that write.
    suite("a subscript writes one element") {
        test("the element at the index is written, and the rest are kept") {
            const logic = parseDealUi(BOARD_VIEW).logic
            const state = initialStateFrom(logic)
            const played = applyViewAction(logic, state, "Play", Value.ofInt(4))
            Assert.equal(played.get("cells")?.elements.length, 9)
            Assert.equal(played.get("cells")?.elements[4].stringValue, "X")
            Assert.equal(played.get("cells")?.elements[0].stringValue, "")
            Assert.equal(played.get("cells")?.elements[8].stringValue, "")
            Assert.equal(played.get("turn")?.stringValue, "O")
        }

        test("the subscript may be an expression, and reads the state as it stands") {
            const logic = parseDealUi(BOARD_VIEW).logic
            const state = initialStateFrom(logic)
            const played = applyViewAction(logic, state, "Mark", Value.ofInt(3))
            // `cells[payload + 1] = turn` sees the turn this action has already
            // written — statements run in order, like every other block.
            Assert.equal(played.get("cells")?.elements[4].stringValue, "O")
            Assert.equal(played.get("turn")?.stringValue, "O")
        }

        test("the list the action read is not touched") {
            const logic = parseDealUi(BOARD_VIEW).logic
            const state = initialStateFrom(logic)
            applyViewAction(logic, state, "Play", Value.ofInt(4))
            // The state is shallow-copied per action, so writing through the
            // array it holds would edit the screen the user is looking at.
            Assert.equal(state.get("cells")?.elements[4].stringValue, "")
        }

        test("a write that cannot be made is dropped, not grown") {
            const logic = parseDealUi(BOARD_VIEW).logic
            const state = initialStateFrom(logic)
            // Out of range, negative, and a target that is not a list: each
            // leaves the state as it was rather than appending a stray row.
            Assert.equal(applyViewAction(logic, state, "Play", Value.ofInt(99)).get("cells")?.elements.length, 9)
            Assert.equal(applyViewAction(logic, state, "Play", Value.ofInt(-1)).get("cells")?.elements.length, 9)
            Assert.isTrue(applyViewAction(logic, state, "NotAList", Value.ofInt(0)).get("cells")?.elements.length === 9)
        }
    }

    // Divergence from DEAL, asserted so it is a decision rather than an
    // accident: DEAL's `arithmetic/int-div-zero` raises E8005, its `int32-*`
    // cases raise E8004 on overflow, and its
    // `stdlib-edge/string-length-dynamic-nonstring` raises E8001. This language
    // runs on int64 with no error channel in an expression, so none of the three
    // is reachable by design: each reads as "no result" — null, or a zero count.
    suite("divergences from DEAL's runtime error model") {
        test("division by zero yields null, not an E8005 error") {
            Assert.isTrue(evalExpr("5 / 0").kind === ValueKind.Null)
            Assert.isTrue(evalExpr("5 % 0").kind === ValueKind.Null)
            Assert.isTrue(evalExpr("5.0 / 0.0").kind === ValueKind.Null)
        }

        test("int64 arithmetic does not overflow at the int32 boundary") {
            Assert.equal(intOf("2147483647 + 1"), 2147483648)
        }

        test("length() of something with no length is 0, not an E8001 error") {
            const state = Value.ofObject()
            state.set("number", Value.ofInt(7))
            Assert.equal(evalWithState("state.number.length()", state).longValue, 0)
            Assert.equal(evalWithState("state.absent.length()", state).longValue, 0)
        }

        /**
         * Where a node was written. Positions are what turn a finding into
         * something a writer can act on: "the control does nothing" is only
         * repairable if it says *which* control, and the AST is the only thing
         * that knows.
         */
        test("the AST keeps where each node was written") {
            // An expression's position is where the expression begins.
            const expr = parseDealUiExpr("1 + 2")
            const shifted = parseDealUiExpr("   a + b")
            const leftOperand = shifted.left
            let report = ""
            report += ` lit=${expr.line}:${expr.column}`
            report += ` shifted=${shifted.line}:${shifted.column}`
            report += leftOperand === undefined ? " left=?" : ` left=${leftOperand.line}:${leftOperand.column}`
            Assert.equal(report.trim(), "lit=1:1 shifted=1:4 left=1:4", `positions:${report}`)

            // And so is a statement's, and the call a finding blames.
            const program = parseDealUi(`export view Screen(state: app.ScreenState): View {
  ui.Column() {
    ui.Button(text: "Press", onClick: action app.Missing {})
  }
}

state {
  total = 0
}

update Unused {
  total = total + 1
}
`)
            const findings = checkViewProgram(program)
            let seen = ""
            for (const finding of findings) {
                const kind = finding.message.includes("no \"update Missing\" block") ? "dispatch"
                    : finding.message.includes("dead logic") ? "dead"
                    : finding.message.includes("never dispatched") ? "dead"
                    : "other"
                seen += `${kind}@${finding.line}:${finding.column} `
            }
            Assert.isTrue(findings.length > 0, "the checker reports something")
            Assert.isTrue(seen.includes("dispatch@3:5"), `the dispatch finding names the button: ${seen}`)
            Assert.isTrue(seen.includes("dead@12:"), `the dead-logic finding names its statement: ${seen}`)
        }

        // A call to a name the language does not have is the fault that reads as
        // a language bug: it evaluates to nothing, so the field it assigns goes
        // null and the screen says "null to play" while every line looks right.
        test("a call to a function the language does not have is an error") {
            const program = parseDealUi(`export view Screen(state: app.ScreenState): View {
  ui.Text(value: state.status)
}

state {
  status = "X to play"
  turn = "X"
}

update Play {
  status = turn + " to play"
  turn = nextTurn(turn)
}
`)
            const findings = checkViewProgram(program)
            let named = ""
            for (const finding of findings) {
                if (finding.message.includes("nextTurn")) {
                    named = `${finding.line}:${finding.column}`
                    Assert.isTrue(finding.severity === CheckSeverity.ERROR, "it is an error, not a warning")
                }
            }
            // The call's own line, so the finding can be acted on. The column is
            // whatever the parser stamped the call with; the line is the part a
            // reader needs.
            Assert.isTrue(named.startsWith("12:"), `the finding points at the call: ${named}`)
            Assert.isTrue(!named.endsWith(":0"), `and at a column, not nowhere: ${named}`)
        }

        test("a call the language does have is not reported") {
            const program = parseDealUi(`export view Screen(state: app.ScreenState): View {
  ui.Text(value: state.status)
}

state {
  status = "a b"
  turn = "X"
}

update Play {
  status = trim(replace(status, " ", "-"))
  turn = "O"
}
`)
            for (const finding of checkViewProgram(program)) {
                Assert.isTrue(!finding.message.includes("no function"), finding.message)
            }
        }

        // The list in `builtins.ets` and the dispatch in `runtime.ets` are two
        // halves of one fact. A name that reached the dispatch but not the list
        // would make the checker complain about a call that works, so every name
        // listed has to answer when it is called.
        test("every name the checker accepts is one the evaluator answers") {
            const canonical: string[] = [
                "abs(-3)", "ceil(1.2)", "contains(\"abc\", \"b\")", "endsWith(\"abc\", \"c\")",
                "floor(1.8)", "int(1.5)", "length(\"abc\")", "number(1)",
                "replace(\"a-b\", \"b\", \"c\")", "round(1.5)", "split(\"a,b\", \",\")",
                "startsWith(\"abc\", \"a\")", "substring(\"abcd\", 1, 3)", "trim(\"  a  \")",
            ]
            for (const call of canonical) {
                const name = call.substring(0, call.indexOf("("))
                Assert.isTrue(isBuiltinFunction(name), `${name} is one the language has`)
                Assert.isTrue(evalExpr(call).kind !== ValueKind.Null, `${call} answers with something`)
            }
            Assert.isTrue(!isBuiltinFunction("nextTurn"), "an invented name is not one of them")
        }

    }
}
