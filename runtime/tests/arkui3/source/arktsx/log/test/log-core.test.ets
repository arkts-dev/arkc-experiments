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

import { Assert, suite, test } from "@koalaui/harness"
import { LogLevel, logLevelLabel, LogEvent, LogSink, Log, ConsoleSink, RingBufferSink, CallbackSink } from "arktsx.log"

class CollectingSink implements LogSink {
  events: LogEvent[] = []
  emit(event: LogEvent): void { this.events.push(event) }
  flush(): void {}
}

export function testLog(): void {
  suite("LogLevel") {
    test("ordering") {
      Assert.isTrue(LogLevel.TRACE.valueOf() < LogLevel.DEBUG.valueOf(), "TRACE < DEBUG")
      Assert.isTrue(LogLevel.INFO.valueOf() < LogLevel.WARN.valueOf(), "INFO < WARN")
      Assert.isTrue(LogLevel.ERROR.valueOf() < LogLevel.FATAL.valueOf(), "ERROR < FATAL")
    }

    test("labels") {
      Assert.equal(logLevelLabel(LogLevel.INFO), "I")
      Assert.equal(logLevelLabel(LogLevel.ERROR), "E")
    }
  }

  suite("Log") {
    test("global level filters events") {
      Log.setLevel(LogLevel.ERROR)
      let sink = new CollectingSink()
      Log.addSink(sink)

      Log.logEvent(LogLevel.INFO, "T", "filtered", "f", 1)
      Assert.isTrue(sink.events.length == 0, "INFO should be filtered")

      Log.logEvent(LogLevel.ERROR, "T", "passes", "f", 2)
      Assert.isTrue(sink.events.length == 1, "ERROR should pass")

      Log.removeSink(sink)
      Log.setLevel(LogLevel.TRACE)
    }

    test("tag level override") {
      Log.setLevel(LogLevel.WARN)
      Log.setTagLevel("Chatty", LogLevel.DEBUG)
      let sink = new CollectingSink()
      Log.addSink(sink)

      Log.logEvent(LogLevel.DEBUG, "Chatty", "passes", "f", 1)
      Assert.isTrue(sink.events.length == 1, "Chatty DEBUG should pass")

      Log.logEvent(LogLevel.DEBUG, "Quiet", "blocked", "f", 2)
      Assert.isTrue(sink.events.length == 1, "Quiet DEBUG should be blocked")

      Log.removeSink(sink)
      Log.setLevel(LogLevel.TRACE)
    }

    test("sink add and remove") {
      let sink = new CollectingSink()
      Log.addSink(sink)
      Log.logEvent(LogLevel.INFO, "T", "m1", "f", 1)
      Assert.isTrue(sink.events.length == 1, "should receive event")

      Log.removeSink(sink)
      Log.logEvent(LogLevel.INFO, "T", "m2", "f", 2)
      Assert.isTrue(sink.events.length == 1, "should not receive after remove")
    }
  }

  suite("ConsoleSink") {
    test("no throw on emit") {
      let sink = new ConsoleSink(false)
      let event = new LogEvent(LogLevel.INFO, "T", "m", "f", 1, 1000, 0)
      sink.emit(event)
    }
  }

  suite("RingBufferSink") {
    test("wrap around") {
      let sink = new RingBufferSink(3)
      sink.emit(new LogEvent(LogLevel.INFO, "T", "m1", "f", 1, 1000, 0))
      sink.emit(new LogEvent(LogLevel.INFO, "T", "m2", "f", 2, 2000, 0))
      sink.emit(new LogEvent(LogLevel.INFO, "T", "m3", "f", 3, 3000, 0))
      sink.emit(new LogEvent(LogLevel.INFO, "T", "m4", "f", 4, 4000, 0))
      let events = sink.getEvents()
      Assert.isTrue(events.length == 3, "should keep 3 events")
      Assert.equal(events[0]!.message, "m2")
      Assert.equal(events[2]!.message, "m4")
    }

    test("clear") {
      let sink = new RingBufferSink(5)
      sink.emit(new LogEvent(LogLevel.INFO, "T", "m", "f", 1, 1000, 0))
      sink.clear()
      Assert.isTrue(sink.getEvents().length == 0, "should be empty after clear")
    }
  }

  suite("CallbackSink") {
    test("forwards event") {
      let captured: LogEvent | undefined = undefined
      let sink = new CallbackSink((event: LogEvent) => { captured = event })
      let event = new LogEvent(LogLevel.INFO, "T", "cb", "f", 1, 1000, 0)
      sink.emit(event)
      Assert.isTrue(captured != undefined, "should capture event")
      Assert.equal(captured!.message, "cb")
    }
  }

  suite("LogEvent") {
    test("toJson serializes fields") {
      let event = new LogEvent(LogLevel.WARN, "Test", "hello", "test.ets", 10, 1000, 0)
      let json = JSON.stringifyJsonElement(event.toJson())
      Assert.isTrue(json.includes("hello"), "should include message")
      Assert.isTrue(json.includes("Test"), "should include tag")
    }
  }
}

export function main(): void {
  testLog()
}
