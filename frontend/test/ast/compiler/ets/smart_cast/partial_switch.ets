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

type Choice = "a" | "b";
enum Side { LEFT, RIGHT }

function visit(x: Choice): void {
    /* @@ partial */switch (x) { case "a": return; }
}
function incompleteReturn(x: Choice): int {
    /* @@ missing */switch (x) { case "a": return 1; }
}
function partialEnum(x: Side) {
    /* @@ enum */switch (x) { case Side.LEFT: return; }
}
function partialBool(value: boolean) {
    /* @@ bool */switch (value) { case true: return; }
}
function complete(x: Choice): int {
    switch (x) { case "a": return 1; case "b": return 2; }
}
function open(x: string) {
    switch (x) { case "a": return; }
}
function fallback(x: Choice) {
    switch (x) { case "a": break; default: break; }
}
function namedCases(x: Side): int {
    const left = Side.LEFT;
    const alias = left;
    switch (x) { case alias: return 1; case Side.RIGHT: return 2; }
}
function variableCase(x: Side, selected: Side) {
    /* @@ variable */switch (x) { case selected: break; case Side.RIGHT: break; }
}
enum Entry { A = 1, B = 1 }
function partialWithEqualValues(x: Entry) {
    /* @@ equal */switch (x) { case Entry.A: return; }
}

/* @@@ partial Warning Warning W192773: Switch over '"a"|"b"' may finish without matching a case. */
/* @@? 22:10 Error Semantic error ESE0104: Not all code paths return a value. */
/* @@@ missing Warning Warning W192773: Switch over '"a"|"b"' may finish without matching a case. */
/* @@@ enum Warning Warning W192773: Switch over 'Side' may finish without matching a case. */
/* @@@ bool Warning Warning W192773: Switch over 'Boolean' may finish without matching a case. */
/* @@@ variable Warning Warning W192773: Switch over 'Side' may finish without matching a case. */
/* @@@ equal Warning Warning W192773: Switch over 'Entry' may finish without matching a case. */
