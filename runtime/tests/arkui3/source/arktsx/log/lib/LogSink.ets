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

import { LogEvent } from "./LogEvent"

/**
 * A destination for log events.
 *
 * Implementations route events to console, files, ring buffers,
 * network collectors, or platform-native logging systems.
 *
 * Mirrors Abseil's `absl::LogSink` interface. Implementations must be
 * safe to call from any thread — `emit()` is invoked synchronously
 * from the calling thread during log macro expansion.
 *
 * If the sink buffers events, implement `flush()` to drain the buffer.
 *
 * **Reentrancy restriction:** `emit()` and `flush()` are called while
 * holding the global Log mutex (non-reentrant). Must NOT call any
 * `Log.*` method (`logEvent`, `setLevel`, `addSink`, `removeSink`)
 * or any `LOG_*` macro from within these methods — doing so will deadlock.
 */
export interface LogSink {
  /**
   * Called synchronously for every log event that passes filtering.
   * The LogEvent is ephemeral — copy any fields you need to retain
   * beyond this call. Must not call back into Log.* or LOG_* macros.
   */
  emit(event: LogEvent): void

  /**
   * Flush any buffered events to the underlying destination.
   * Called before process termination (on FATAL) and periodically
   * by async sinks.
   */
  flush(): void
}
