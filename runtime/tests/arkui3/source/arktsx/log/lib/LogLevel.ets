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
 * Log severity levels, ordered from most verbose to most severe.
 *
 * Mirrors the standard log level hierarchy used by Abseil, Android logcat,
 * and syslog: TRACE < DEBUG < INFO < WARN < ERROR < FATAL.
 *
 * Compile-time stripping uses these numeric values:
 *   ARKTSX_MIN_LOG_LEVEL=2 (INFO) strips TRACE and DEBUG entirely.
 */
export enum LogLevel {
  /** Extremely verbose — frame-level detail, per-draw-call tracing. */
  TRACE = 0,
  /** Developer diagnostics — useful during development, stripped in release. */
  DEBUG = 1,
  /** Normal operational events — the default production level. */
  INFO = 2,
  /** Unexpected but recoverable — degraded operation, retries, timeouts. */
  WARN = 3,
  /** Errors requiring attention — feature broken but app continues. */
  ERROR = 4,
  /** Fatal — terminates the process after flushing all sinks. */
  FATAL = 5,
}

/**
 * Compile-time minimum log level.
 *
 * Log statements below this level are eliminated by the ArkTS compiler's
 * dead-code elimination. Set to INFO (2) for release builds to strip all
 * TRACE and DEBUG calls.
 */
export const ARKTSX_MIN_LOG_LEVEL: LogLevel = LogLevel.TRACE

/**
 * Returns a single-character label for the level, matching glog convention:
 * T=TRACE, D=DEBUG, I=INFO, W=WARN, E=ERROR, F=FATAL.
 */
export function logLevelLabel(level: LogLevel): string {
  switch (level) {
    case LogLevel.TRACE: return "T"
    case LogLevel.DEBUG: return "D"
    case LogLevel.INFO:  return "I"
    case LogLevel.WARN:  return "W"
    case LogLevel.ERROR: return "E"
    case LogLevel.FATAL: return "F"
    default:             return "?"
  }
}

/**
 * Returns the human-readable name for a log level.
 */
export function logLevelName(level: LogLevel): string {
  switch (level) {
    case LogLevel.TRACE: return "TRACE"
    case LogLevel.DEBUG: return "DEBUG"
    case LogLevel.INFO:  return "INFO"
    case LogLevel.WARN:  return "WARN"
    case LogLevel.ERROR: return "ERROR"
    case LogLevel.FATAL: return "FATAL"
    default:             return "UNKNOWN"
  }
}
