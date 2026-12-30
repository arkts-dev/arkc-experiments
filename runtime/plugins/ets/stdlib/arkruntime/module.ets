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

module arkruntime with
    "./AbcFile.ets",
    "./AbcLinker.ets",
    "./AniAnnotations.ets",
    "./AsyncContext.ets",
    "./AsyncWaitQueue.ets",
    "./BootLinker.ets",
    "./Box.ets",
    "./Coroutine.ets",
    "./Function.ets",
    "./GC.ets",
    "./InMemoryAbcLinker.ets",
    "./Job.ets",
    "./Linker.ets",
    "./LinkerErrors.ets",
    "./LoadLibrary.ets",
    "./Reflect.ets",
    "./ReflectConstructor.ets",
    "./ReflectField.ets",
    "./ReflectInstanceField.ets",
    "./ReflectInstanceMethod.ets",
    "./ReflectInternals.ets",
    "./ReflectMethod.ets",
    "./ReflectProxy.ets",
    "./ReflectStaticField.ets",
    "./ReflectStaticMethod.ets",
    "./Runtime.ets",
    "./StackTrace.ets",
    "./StackTraceHelper.ets",
    "./SyncPrimitives.ets",
    "./Tuple.ets",
    "./Type.ets",
    "./annotation.ets",
    "./stub.ets";

import { AtomicLong } from "std/concurrency";
