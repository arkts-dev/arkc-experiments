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

/**
 * @arktsx/log — Flat structured logging for ArkTS.
 *
 * ===== Quick Start =====
 *
 *   import { Log, LOG_I, ConsoleSink } from "arktsx.log"
 *
 *   Log.addSink(new ConsoleSink())
 *   Log.setLevel(LogLevel.INFO)
 *   Log.setTagLevel("TileLoader", LogLevel.DEBUG)  // crank up one module
 *
 *   LOG_I("TileLoader", "loaded ${count} tiles")
 *   LOG_E("Dispatcher", "coroutine panicked: ${error}")
 *
 * ===== Compile-Time Stripping =====
 *
 * Set ARKTSX_MIN_LOG_LEVEL in LogLevel.ets.
 * Below-threshold LOG_* calls are dead-code eliminated from the binary.
 */

// Core
export { LogLevel, ARKTSX_MIN_LOG_LEVEL, logLevelLabel, logLevelName } from "./LogLevel"
export { LogEvent } from "./LogEvent"
export { LogSink } from "./LogSink"

// Configuration
export { Log } from "./Log"

// Sinks
export { ConsoleSink, RingBufferSink, CallbackSink } from "./sinks"

// Macros
export {
  LOG_T, LOG_D, LOG_I, LOG_W, LOG_E, LOG_F,
  setFatalHandler,
  LOG_D_IF, LOG_I_IF, LOG_W_IF, LOG_E_IF,
  LOG_D_EVERY_N, LOG_I_EVERY_N, LOG_W_EVERY_N, LOG_E_EVERY_N,
  LOG_D_FIRST_N, LOG_I_FIRST_N, LOG_W_FIRST_N, LOG_E_FIRST_N,
  CHECK, CHECK_EQ, CHECK_EQ_INT, CHECK_NOT_NULL,
} from "./macros"
