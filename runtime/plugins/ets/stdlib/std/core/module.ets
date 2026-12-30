/*
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

module std.core with
    "./Array.ets",
    "./ArrayBuffer.ets",
    "./ArrayLike.ets",
    "./BigInt.ets",
    "./Boolean.ets",
    "./BuiltinArray.ets",
    "./BuiltinArrayAlgorithms.ets",
    "./BuiltinArraySort.ets",
    "./Byte.ets",
    "./Char.ets",
    "./Comparable.ets",
    "./Console.ets",
    "./ConsoleHelper.ets",
    "./DataView.ets",
    "./Date.ets",
    "./Double.ets",
    "./Enum.ets",
    "./Error.ets",
    "./ErrorHandler.ets",
    "./ErrorOptions.ets",
    "./Errors.ets",
    "./Exceptions.ets",
    "./FinalizableWeakRef.ets",
    "./FinalizationRegistry.ets",
    "./Float.ets",
    "./Function.ets",
    "./Functions.ets",
    "./Global.ets",
    "./Int.ets",
    "./Intl.ets",
    "./Iterator.ets",
    "./Jsonx.ets",
    "./LRU.ets",
    "./Long.ets",
    "./Map.ets",
    "./Math.ets",
    "./Never.ets",
    "./Null.ets",
    "./Numeric.ets",
    "./Object.ets",
    "./Process.ets",
    "./Promise.ets",
    "./PromiseRef.ets",
    "./ReadonlyArray.ets",
    "./RegExp.ets",
    "./RejectedHandler.ets",
    "./Set.ets",
    "./Short.ets",
    "./SparseArray.ets",
    "./String.ets",
    "./StringBuilder.ets",
    "./SyncPrimitives.ets",
    "./System.ets",
    "./Thread.ets",
    "./Throwable.ets",
    "./Tuple.ets",
    "./TypedArrays.ets",
    "./TypedUArrays.ets",
    "./Void.ets",
    "./WeakRef.ets",
    "./_initializerBlock_.ets",
    "./deepcopy.ets",
    "./json.ets";

import {
    Runtime, StackTrace, StackTraceElement, SyncEvent, SyncWaitersList, Type,
    annotation, getBootLinker, reflect, stub
} from "arkruntime";
import { CoroutineExtras } from "arkruntime/debug";
import { PI, E, LN10, LN2, LOG2E, LOG10E, SQRT1_2, SQRT2 } from "std/math/consts";
