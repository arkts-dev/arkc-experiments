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

import { LogLevel, ARKTSX_MIN_LOG_LEVEL } from "./LogLevel"
import { Log } from "./Log"

export function LOG_T(tag: string, message: string, properties?: Record<string, string>): void {
  if (LogLevel.TRACE.valueOf() >= ARKTSX_MIN_LOG_LEVEL.valueOf()) {
    Log.logEvent(LogLevel.TRACE, tag, message, "unknown", 0, properties)
  }
}

export function LOG_D(tag: string, message: string, properties?: Record<string, string>): void {
  if (LogLevel.DEBUG.valueOf() >= ARKTSX_MIN_LOG_LEVEL.valueOf()) {
    Log.logEvent(LogLevel.DEBUG, tag, message, "unknown", 0, properties)
  }
}

export function LOG_I(tag: string, message: string, properties?: Record<string, string>): void {
  if (LogLevel.INFO.valueOf() >= ARKTSX_MIN_LOG_LEVEL.valueOf()) {
    Log.logEvent(LogLevel.INFO, tag, message, "unknown", 0, properties)
  }
}

export function LOG_W(tag: string, message: string, properties?: Record<string, string>): void {
  if (LogLevel.WARN.valueOf() >= ARKTSX_MIN_LOG_LEVEL.valueOf()) {
    Log.logEvent(LogLevel.WARN, tag, message, "unknown", 0, properties)
  }
}

export function LOG_E(tag: string, message: string, properties?: Record<string, string>): void {
  if (LogLevel.ERROR.valueOf() >= ARKTSX_MIN_LOG_LEVEL.valueOf()) {
    Log.logEvent(LogLevel.ERROR, tag, message, "unknown", 0, properties)
  }
}

// ---- Fatal ----

export function setFatalHandler(handler: () => void): void {
  Log.fatalHandler = handler
}

export function LOG_F(tag: string, message: string, properties?: Record<string, string>): void {
  Log.logEvent(LogLevel.FATAL, tag, message, "unknown", 0, properties)
  let handler = Log.fatalHandler
  if (handler != undefined) {
    handler!()
  }
}

// ---- Conditional ----

export function LOG_D_IF(tag: string, condition: boolean, message: string, properties?: Record<string, string>): void {
  if (condition) { LOG_D(tag, message, properties) }
}

export function LOG_I_IF(tag: string, condition: boolean, message: string, properties?: Record<string, string>): void {
  if (condition) { LOG_I(tag, message, properties) }
}

export function LOG_W_IF(tag: string, condition: boolean, message: string, properties?: Record<string, string>): void {
  if (condition) { LOG_W(tag, message, properties) }
}

export function LOG_E_IF(tag: string, condition: boolean, message: string, properties?: Record<string, string>): void {
  if (condition) { LOG_E(tag, message, properties) }
}

// ---- Rate-limited ----
//
// Counters are per-tag, never evict. Tags MUST be static strings.

function getOrCreateCounter(map: containers.ConcurrentHashMap<string, AtomicInt>, key: string): AtomicInt {
  let counter = map.get(key)
  if (counter == undefined) {
    counter = new AtomicInt(0)
    map.set(key, counter!)
  }
  return counter!
}

function shouldLogEveryN(key: string, n: int): boolean {
  let counter = getOrCreateCounter(Log.everyNCounter, key)
  let current = counter!.load() + 1
  counter!.store(current)
  return (current % n) == 1
}

export function LOG_D_EVERY_N(tag: string, n: int, message: string, properties?: Record<string, string>): void {
  if (shouldLogEveryN(tag, n)) { LOG_D(tag, message, properties) }
}

export function LOG_I_EVERY_N(tag: string, n: int, message: string, properties?: Record<string, string>): void {
  if (shouldLogEveryN(tag, n)) { LOG_I(tag, message, properties) }
}

export function LOG_W_EVERY_N(tag: string, n: int, message: string, properties?: Record<string, string>): void {
  if (shouldLogEveryN(tag, n)) { LOG_W(tag, message, properties) }
}

export function LOG_E_EVERY_N(tag: string, n: int, message: string, properties?: Record<string, string>): void {
  if (shouldLogEveryN(tag, n)) { LOG_E(tag, message, properties) }
}

// ---- First-N ----

function shouldLogFirstN(key: string, n: int): boolean {
  let counter = getOrCreateCounter(Log.firstNCounter, key)
  let current = counter!.load()
  if (current < n) {
    counter!.store(current + 1)
    return true
  }
  return false
}

export function LOG_D_FIRST_N(tag: string, n: int, message: string, properties?: Record<string, string>): void {
  if (shouldLogFirstN(tag, n)) { LOG_D(tag, message, properties) }
}

export function LOG_I_FIRST_N(tag: string, n: int, message: string, properties?: Record<string, string>): void {
  if (shouldLogFirstN(tag, n)) { LOG_I(tag, message, properties) }
}

export function LOG_W_FIRST_N(tag: string, n: int, message: string, properties?: Record<string, string>): void {
  if (shouldLogFirstN(tag, n)) { LOG_W(tag, message, properties) }
}

export function LOG_E_FIRST_N(tag: string, n: int, message: string, properties?: Record<string, string>): void {
  if (shouldLogFirstN(tag, n)) { LOG_E(tag, message, properties) }
}

// ---- CHECK ----

export function CHECK(condition: boolean, message: string): void {
  if (!condition) { LOG_F("CHECK", "CHECK failed: " + message) }
}

export function CHECK_EQ(a: string, b: string, message: string): void {
  if (a != b) { LOG_F("CHECK", `CHECK_EQ failed: ${a} != ${b} — ${message}`) }
}

export function CHECK_EQ_INT(a: int, b: int, message: string): void {
  if (a != b) { LOG_F("CHECK", `CHECK_EQ failed: ${a.toString()} != ${b.toString()} — ${message}`) }
}

export function CHECK_NOT_NULL(ref: Object | undefined, message: string): void {
  if (ref == undefined) { LOG_F("CHECK", "CHECK_NOT_NULL failed: " + message) }
}
