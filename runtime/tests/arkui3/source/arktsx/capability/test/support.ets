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

import { ExtensionHost, HostFunction } from "arktsx.capability"

export const HOST_RECORD: string = "arktsx.capability.test.hostlib.HostFns"

/** The authority the extensions in these tests hold. Nothing else is reachable. */
export function hostAuthority(): ExtensionHost {
    return new ExtensionHost([
        new HostFunction("maxOf", HOST_RECORD, "maxOf", ["i32", "i32"], "i32"),
        new HostFunction("minOf", HOST_RECORD, "minOf", ["i32", "i32"], "i32"),
        new HostFunction("greet", HOST_RECORD, "greet", ["std.core.String"], "std.core.String"),
        new HostFunction("stringLength", HOST_RECORD, "stringLength", ["std.core.String"], "i32"),
        new HostFunction("mix", HOST_RECORD, "mix", ["f64", "f64"], "f64"),
    ])
}

export function arg1(value: Any): FixedArray<Any> {
    const args = new FixedArray<Any>(1)
    args[0] = value
    return args
}

export function arg2(first: Any, second: Any): FixedArray<Any> {
    const args = new FixedArray<Any>(2)
    args[0] = first
    args[1] = second
    return args
}

export function arg3(first: Any, second: Any, third: Any): FixedArray<Any> {
    const args = new FixedArray<Any>(3)
    args[0] = first
    args[1] = second
    args[2] = third
    return args
}
