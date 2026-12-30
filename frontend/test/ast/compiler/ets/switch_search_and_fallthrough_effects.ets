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

function unmatchedTestWrite(tag: string): int {
    let x: string | null = "before";
    // @SuppressWarnings("W1068706")
    switch (tag) { case ((x = null) ?? "other"): return 0; }
    return /* @@ unmatched */x.length;
}
function middleDefaultTestWrite(tag: string): int {
    let x: string | null = "before";
    switch (tag) {
        default: return /* @@ default */x.length;
        // @SuppressWarnings("W1068706")
        case ((x = null) ?? "other"): return 0;
    }
}
function fallthroughSkipsTest(tag: string): int {
    let x: string | null = "before";
    switch (tag) {
        case "first": x = null;
        case (x = "second"): return /* @@ fallthrough */x.length;
    }
    return 0;
}
/* @@@ unmatched Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ default Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ fallthrough Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

async function replacedDuringCase(input: string | undefined): Promise<int> {
    let value: string | undefined = input;
    const run = async (): Promise<int> => {
        switch (value) {
            case await Promise.resolve<string>("yes"): break;
            default: return 0;
        }
        return /* @@ suspended */value.length;
    };
    const pending = run();
    value = undefined;
    return await pending;
}
/* @@@ suspended Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

function onlyB(value: string): string { return value; }
function replacedBeforeNextLabel(value: string): int {
    switch (value) {
        case (value = "a"): return 1;
        case /* @@ call */onlyB(/* @@ argument */value): return 2;
        default: return 0;
    }
}

function replacedOnExit(value: string): string {
    done: while (true) {
        try {
            switch (value) {
                case "a": value = "c"; break done;
                case "b": break done;
                default: return "a";
            }
        } finally {
            if (value === "b") { return "a"; }
        }
    }
    return /* @@ replaced */value;
}
