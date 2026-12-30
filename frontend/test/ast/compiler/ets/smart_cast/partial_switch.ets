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

enum Side { LEFT, RIGHT }

function visit(x: string): void {
    /* @@ partial */switch (x) { case "a": return; }
}
function incompleteReturn(x: string): int {
    /* @@ missing */switch (x) { case "a": return 1; }
}
function partialEnum(x: Side) {
    /* @@ enum */switch (x) { case Side.LEFT: return; }
}
function partialBool(value: boolean) {
    /* @@ bool */switch (value) { case true: return; }
}
function complete(x: string): int {
    switch (x) { case "a": return 1; case "b": return 2; default: return 0; }
}
function open(x: string) {
    switch (x) { case "a": return; }
}
function fallback(x: string) {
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

/* @@? 21:10 Error Semantic error ESE0104: Not all code paths return a value. */
/* @@@ enum Warning Warning W192773: The switch over 'Side' may finish without matching a case. */
/* @@@ bool Warning Warning W192773: The switch over 'Boolean' may finish without matching a case. */
/* @@@ variable Warning Warning W192773: The switch over 'Side' may finish without matching a case. */
/* @@@ equal Warning Warning W192773: The switch over 'Entry' may finish without matching a case. */
