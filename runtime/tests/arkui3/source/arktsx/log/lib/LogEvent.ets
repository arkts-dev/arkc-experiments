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

import { LogLevel, logLevelLabel } from "./LogLevel"

/**
 * A single structured log event.
 *
 * Mirrors Abseil's `absl::LogEntry` data model: severity, source location,
 * timestamp, thread ID, message text, and optional structured key-value
 * properties for machine-readability.
 *
 * LogEvent instances are ephemeral — sinks that need to retain data beyond
 * the `emit()` call must copy the fields they need.
 */
export class LogEvent {
  /** Severity level. */
  readonly level: LogLevel
  /** Logger tag (e.g. "TileLoader", "WindowDrawer"). */
  readonly tag: string
  /** The formatted message text. */
  readonly message: string
  /** Source file name. Set manually — ArkTS has no __FILE__ equivalent. */
  readonly file: string
  /** Source line number. Set manually — ArkTS has no __LINE__ equivalent. */
  readonly line: int
  /** Milliseconds since Unix epoch at event creation. */
  readonly timestamp: long
  /** OS thread identifier. */
  readonly threadId: int
  /**
   * Optional structured key-value properties for machine parsing.
   * All values are strings (ArkTS 1.2 limitation — no `Any` in records).
   * Treat as immutable after construction; no `Readonly` wrapper to
   * avoid ArkTS 1.2 method-access restrictions on readonly types.
   */
  readonly properties: Record<string, string> | undefined

  constructor(
    level: LogLevel,
    tag: string,
    message: string,
    file: string,
    line: int,
    timestamp: long,
    threadId: int,
    properties?: Record<string, string> | undefined
  ) {
    this.level = level
    this.tag = tag
    this.message = message
    this.file = file
    this.line = line
    this.timestamp = timestamp
    this.threadId = threadId
    this.properties = properties ?? undefined
  }

  /**
   * Formats the event as a single-line string in glog-compatible format:
   *
   *   Lyyyymmdd hh:mm:ss.uuuuuu threadid file:line] tag message
   *
   * Example:
   *   I20260802 15:42:31 ms 24395 tileLoader.ets:42] TileLoader loaded 12 tiles in 340ms
   */
  toString(): string {
    let formatted = timestampToString(this.timestamp)
    return `${logLevelLabel(this.level)}${formatted} ${this.threadId.toString()} ${this.file}:${this.line.toString()}] ${this.tag} ${this.message}`
  }

  /**
   * Like toString() but also appends structured properties as "key=value" pairs.
   * The caller must pass the list of keys to format (ArkTS 1.2 limitation:
   * we can't dynamically enumerate Record<string,string> keys at runtime).
   */
  toStringWithProps(propKeys: string[]): string {
    let base = this.toString()
    let properties = this.properties
    if (properties == undefined || propKeys.length == 0) {
      return base
    }
    let parts = base
    for (let i = 0; i < propKeys.length; i++) {
      let key = propKeys[i]!
      let value = properties[key]
      if (value != undefined) {
        parts += " " + key + "=" + value
      }
    }
    return parts
  }

  /**
   * Serializes this event as a jsonx.JsonElement for structured sinks
   * (HTTP collectors, log aggregators). Serialize to string with
   * `JSON.stringifyJsonElement(event.toJson())`.
   */
  toJson(): jsonx.JsonElement {
    let obj = new jsonx.JsonElement()
    obj.setElement("level", jsonx.JsonElement.createInteger(this.level.valueOf()))
    obj.setElement("tag", jsonx.JsonElement.createString(this.tag))
    obj.setElement("message", jsonx.JsonElement.createString(this.message))
    obj.setElement("timestamp", jsonx.JsonElement.createInteger(Long.toInt(this.timestamp)))
    obj.setElement("file", jsonx.JsonElement.createString(this.file))
    obj.setElement("line", jsonx.JsonElement.createInteger(this.line))
    return obj
  }
}

/**
 * Precomputed cumulative days since epoch (1970-01-01) for each year,
 * from 1970 through 2100. YEAR_DAYS[y - 1970] = days to Jan 1 of year y.
 */
const YEAR_DAYS: int[] = buildYearDaysTable()

function buildYearDaysTable(): int[] {
  let table: int[] = []
  let cumulative = 0
  for (let y = 1970; y <= 2100; y++) {
    table.push(cumulative)
    cumulative += isLeapYear(y) ? 366 : 365
  }
  return table
}

/**
 * Converts a millisecond timestamp to "yyyymmdd hh:mm:ss.uuuuuu" format.
 */
function timestampToString(ms: long): string {
  // All integer arithmetic — no floating-point conversions needed.
  let totalSeconds = Long.toInt(ms / 1000)
  let totalMillis = Long.toInt(ms % 1000)

  // Days since 1970-01-01.
  let days = totalSeconds / 86400
  let secOfDay = totalSeconds % 86400

  // Binary search precomputed year table (O(log N) instead of O(year)).
  let year = 1970
  let lo = 0
  let hi = YEAR_DAYS.length - 1
  while (lo <= hi) {
    let mid = (lo + hi) / 2
    if (YEAR_DAYS[mid]! <= days) {
      year = 1970 + mid
      lo = mid + 1
    } else {
      hi = mid - 1
    }
  }
  days -= YEAR_DAYS[year - 1970]!

  let month = 0
  let leapDays = isLeapYear(year) ? LEAP_MONTH_DAYS : NONLEAP_MONTH_DAYS
  while (month < 12 && days >= leapDays[month]!) {
    days -= leapDays[month]!
    month++
  }
  let day = days + 1
  let m = month + 1

  let hours = secOfDay / 3600
  let minutes = (secOfDay % 3600) / 60
  let seconds = secOfDay % 60
  let microseconds = totalMillis * 1000

  return `${pad4(year)}${pad2(m)}${pad2(day)} ${pad2(hours)}:${pad2(minutes)}:${pad2(seconds)}.${pad6(microseconds)}`
}

function isLeapYear(year: int): boolean {
  return (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
}

// Precomputed month-day tables (module init, no per-call allocation).
const NONLEAP_MONTH_DAYS: int[] = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
const LEAP_MONTH_DAYS: int[]     = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

function pad2(n: int): string {
  return (n < 10 ? "0" : "") + n.toString()
}

function pad4(n: int): string {
  if (n >= 1000) return n.toString()
  if (n >= 100) return "0" + n.toString()
  if (n >= 10) return "00" + n.toString()
  return "000" + n.toString()
}

function pad6(n: int): string {
  if (n >= 100000) return n.toString()
  if (n >= 10000) return "0" + n.toString()
  if (n >= 1000) return "00" + n.toString()
  if (n >= 100) return "000" + n.toString()
  if (n >= 10) return "0000" + n.toString()
  return "00000" + n.toString()
}
