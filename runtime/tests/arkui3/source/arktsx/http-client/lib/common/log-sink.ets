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

import { LogSink, LogEvent, LOG_W } from "arktsx.log"

/**
 * A LogSink that batches events and POSTs them as JSON via a
 * user-provided callback. Events are serialized with jsonx
 * via `LogEvent.toJson()` + `JSON.stringifyJsonElement`.
 *
 * Usage:
 *   let sink = new BatchHttpSink("https://logs.example.com/api/logs",
 *       (url, body) => { httpClient.request(url, "POST", { body: body }) })
 *   Log.addSink(sink)
 */
export class BatchHttpSink implements LogSink {
  private batch: LogEvent[] = []
  private url: string
  private batchSize: int
  private send: (url: string, body: string) => void

  constructor(
    url: string,
    send: (url: string, body: string) => void,
    batchSize: int = 50
  ) {
    this.url = url
    this.send = send
    this.batchSize = batchSize
  }

  emit(event: LogEvent): void {
    if (event.tag == "BatchHttpSink") {
      return
    }
    this.batch.push(event)
    if (this.batch.length >= this.batchSize) {
      this.flush()
    }
  }

  flush(): void {
    if (this.batch.length == 0) {
      return
    }
    let events = this.batch
    this.batch = []
    try {
      let array = new jsonx.JsonElement()
      for (let i = 0; i < events.length; i++) {
        array.setElement(i.toString(), events[i]!.toJson())
      }
      this.send(this.url, JSON.stringifyJsonElement(array))
    } catch (e) {
      LOG_W("BatchHttpSink", `flush failed: ${e}`)
    }
  }
}
