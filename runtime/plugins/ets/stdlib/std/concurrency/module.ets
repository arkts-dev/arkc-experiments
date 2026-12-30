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

module std.concurrency with
    "./AsyncMutex.ets",
    "./Atomics.ets",
    "./ConcurrencyHelpers.ets",
    "./EventLoop.ets",
    "./Launch.ets",
    "./LegacyAtomics.ets";

import { AsyncWaitQueue, Coroutine, SyncEvent, SyncQueueSpinlock } from "arkruntime";
import { CoroutineExtras } from "arkruntime/debug";
