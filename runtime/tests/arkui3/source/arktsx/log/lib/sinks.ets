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
 * Sink that writes formatted log events to stdout (INFO and below)
 * and stderr (WARN and above), with ANSI color codes on terminals.
 *
 * This is the default sink for desktop/server platforms.
 */
export class ConsoleSink implements LogSink {
  /** Whether to emit ANSI color codes. */
  private color: boolean

  constructor(color: boolean = true) {
    this.color = color
  }

  emit(event: LogEvent): void {
    let line = event.toString()
    let isError = event.level.valueOf() >= LogLevel.WARN.valueOf()

    // Strip ANSI escape bytes from message text to prevent injection
    // before wrapping in our own color codes.
    line = sanitizeAnsi(line)

    if (this.color) {
      line = this.colorize(line, event.level.valueOf())
    }

    if (isError) {
      console.error(line)
    } else {
      console.log(line)
    }
  }

  flush(): void {
    // Console writes are synchronous — no buffering to flush.
  }

  private colorize(line: string, level: int): string {
    // ANSI color codes.
    if (level == LogLevel.TRACE.valueOf()) return "\x1B[90m" + line + "\x1B[0m"
    if (level == LogLevel.DEBUG.valueOf()) return "\x1B[36m" + line + "\x1B[0m"
    if (level == LogLevel.WARN.valueOf())  return "\x1B[33m" + line + "\x1B[0m"
    if (level == LogLevel.ERROR.valueOf()) return "\x1B[31m" + line + "\x1B[0m"
    if (level == LogLevel.FATAL.valueOf()) return "\x1B[35m" + line + "\x1B[0m"
    return line  // INFO / default
  }
}

/**
 * A fixed-size in-memory ring buffer sink that retains the most recent
 * N events. Use for crash post-mortem analysis — on FATAL, the buffer
 * contents can be dumped to a file before process termination.
 *
 * Uses a cursor-based ring: O(1) per emit, no array shifts.
 */
export class RingBufferSink implements LogSink {
  private buffer: (LogEvent | undefined)[]
  private cursor: int
  private count: int
  private capacity: int

  constructor(capacity: int = 1000) {
    this.capacity = capacity
    this.buffer = []
    this.cursor = 0
    this.count = 0
    // Pre-allocate slots.
    for (let i = 0; i < capacity; i++) {
      this.buffer.push(undefined)
    }
  }

  emit(event: LogEvent): void {
    this.buffer[this.cursor] = event
    this.cursor = (this.cursor + 1) % this.capacity
    if (this.count < this.capacity) {
      this.count++
    }
  }

  flush(): void {
    // Ring buffer is always in memory — flush is a no-op.
    // Use getEvents()/getLines() to retrieve before calling clear().
  }

  /**
   * Returns all events in insertion order (oldest first).
   */
  getEvents(): LogEvent[] {
    let result: LogEvent[] = []
    if (this.count == 0) {
      return result
    }
    let start = this.count < this.capacity
      ? 0
      : this.cursor
    for (let i = 0; i < this.count; i++) {
      let index = (start + i) % this.capacity
      let entry = this.buffer[index]
      if (entry != undefined) {
        result.push(entry!)
      }
    }
    return result
  }

  /**
   * Returns all events as formatted strings (one per line).
   */
  getLines(): string[] {
    let events = this.getEvents()
    let result: string[] = []
    for (let i = 0; i < events.length; i++) {
      result.push(events[i]!.toString())
    }
    return result
  }

  /**
   * Clears the ring buffer.
   */
  clear(): void {
    for (let i = 0; i < this.capacity; i++) {
      this.buffer[i] = undefined
    }
    this.cursor = 0
    this.count = 0
  }
}

/**
 * A sink that forwards events to a user-provided callback function.
 * Useful for MCP bridges, network log collectors, or test assertions.
 */
export class CallbackSink implements LogSink {
  private callback: (event: LogEvent) => void

  constructor(callback: (event: LogEvent) => void) {
    this.callback = callback
  }

  emit(event: LogEvent): void {
    this.callback(event)
  }

  flush(): void {
    // No buffering.
  }

  /**
   * Replaces the callback.
   */
  setCallback(callback: (event: LogEvent) => void): void {
    this.callback = callback
  }
}

/**
 * Strips ANSI escape sequences (ESC[...m etc.) from a string
 * to prevent log-message injection attacks on terminal output.
 * Removes sequences matching ESC [ ... m and ESC ] ... BEL.
 */
function sanitizeAnsi(input: string): string {
  // Clean-span approach: track range of clean text and append in one
  // substring() per span. Avoids per-character substring allocations.
  let result = ""
  let cleanStart = 0
  let position = 0
  while (position < input.length) {
    // ESC is 0x1B.
    let code = input.charCodeAt(position)
    if (code != 0x1B) {
      position++
      continue
    }
    // Flush clean span before the ESC.
    if (position > cleanStart) {
      result += input.substring(cleanStart, position)
    }
    position++  // skip ESC
    // CSI: ESC [ ... final-byte
    if (position < input.length && input.charCodeAt(position) == 0x5B) {  // '['
      position++
      while (position < input.length) {
        let c = input.charCodeAt(position)
        if (c >= 0x30 && c <= 0x3F || c == 0x3B || c == 0x3A) {  // digits, ;, :
          position++
          continue
        }
        if (c >= 0x40 && c <= 0x7E) {  // final byte
          position++
        }
        break
      }
    }
    // OSC: ESC ] ... BEL or ESC ] ... ESC \
    else if (position < input.length && input.charCodeAt(position) == 0x5D) {  // ']'
      position++
      while (position < input.length) {
        let c = input.charCodeAt(position)
        position++
        if (c == 0x07 || c == 0x1B) {  // BEL or ESC
          break
        }
      }
    }
    // Unknown ESC — skip next char
    else if (position < input.length) {
      position++
    }
    cleanStart = position
  }
  // Flush final clean span.
  if (position > cleanStart) {
    result += input.substring(cleanStart, position)
  }
  return result
}
