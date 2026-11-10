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

import { LogLevel } from "./LogLevel"
import { LogEvent } from "./LogEvent"
import { LogSink } from "./LogSink"

/**
 * Flat global logging configuration — lock-free on the hot path.
 *
 * - level: AtomicInt
 * - tagLevels: write-once-at-init, read-many (safe without locks)
 * - sinks: copy-on-write array (addSink/removeSink allocates, logEvent reads)
 * - counters: Map<string, AtomicInt>
 */
export class Log {
  private static level: AtomicInt = new AtomicInt(LogLevel.TRACE.valueOf())
  private static tagLevels: containers.ConcurrentHashMap<string, LogLevel> = new containers.ConcurrentHashMap<string, LogLevel>()
  private static sinks: LogSink[] = []

  // Rate-limit counters — lock-free per-key AtomicInt.
  static readonly everyNCounter: containers.ConcurrentHashMap<string, AtomicInt> = new containers.ConcurrentHashMap<string, AtomicInt>()
  static readonly firstNCounter: containers.ConcurrentHashMap<string, AtomicInt> = new containers.ConcurrentHashMap<string, AtomicInt>()

  // Fatal handler — called after every LOG_F.
  static fatalHandler: (() => void) | undefined = undefined

  private constructor() {}

  // ---- Configuration ----

  static setLevel(level: LogLevel): void {
    Log.level.store(level.valueOf())
  }

  static getLevel(): LogLevel {
    let value = Log.level.load()
    if (value == LogLevel.TRACE.valueOf()) return LogLevel.TRACE
    if (value == LogLevel.DEBUG.valueOf()) return LogLevel.DEBUG
    if (value == LogLevel.INFO.valueOf())  return LogLevel.INFO
    if (value == LogLevel.WARN.valueOf())  return LogLevel.WARN
    if (value == LogLevel.ERROR.valueOf()) return LogLevel.ERROR
    return LogLevel.FATAL
  }

  /** Write-once-at-init. Not safe for concurrent mutation during logging. */
  static setTagLevel(tag: string, level: LogLevel): void {
    Log.tagLevels.set(tag, level)
  }

  private static effectiveLevel(tag: string): LogLevel {
    return Log.tagLevels.get(tag) ?? Log.getLevel()
  }

  // ---- Sinks (copy-on-write) ----

  static addSink(sink: LogSink): void {
    let copy: LogSink[] = []
    for (let i = 0; i < Log.sinks.length; i++) { copy.push(Log.sinks[i]!) }
    copy.push(sink)
    Log.sinks = copy
  }

  static removeSink(sink: LogSink): void {
    let copy: LogSink[] = []
    for (let i = 0; i < Log.sinks.length; i++) {
      if (Log.sinks[i] !== sink) { copy.push(Log.sinks[i]!) }
    }
    Log.sinks = copy
  }

  // ---- Core dispatch (lock-free on hot path) ----

  static logEvent(
    level: LogLevel,
    tag: string,
    message: string,
    file: string,
    line: int,
    properties?: Record<string, string>
  ): void {
    if (level.valueOf() < Log.effectiveLevel(tag).valueOf()) {
      return
    }
    let timestamp: long = Date.now()
    let event = new LogEvent(level, tag, message, file, line, timestamp, 0, properties)

    // Snapshot the current sinks array (atomic reference read).
    let currentSinks = Log.sinks
    for (let i = 0; i < currentSinks.length; i++) {
      currentSinks[i]!.emit(event)
    }
  }

  static flushAll(): void {
    let currentSinks = Log.sinks
    for (let i = 0; i < currentSinks.length; i++) {
      currentSinks[i]!.flush()
    }
  }
}
