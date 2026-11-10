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

import { testHttpClient } from "./HttpClient.test"
import { testFetchUtility } from "./fetch.test"
import { testProxy } from "./Proxy.test"
import { testStringReaderUtf8Boundary } from "./StringReader.test"
import { testWebSocket } from "./WebSocket.test"
import { testWebSocketFragmentation } from "./WebSocketFragmentation.test"
import { testWebSocketHandshakeRace } from "./WebSocketHandshakeRace.test"
import { testWebSocketPrebufferRace } from "./WebSocketPrebufferRace.test"
import { testStressConcurrentOpenClose } from "./Stress.test"
import { testShutdownRaceStress } from "./ShutdownRace.test"
import { testWebSocketCreative } from "./WebSocketCreative.test"
import { Libc } from "arktsx.libc"

export function main(): void {
    Libc.initCrashHandlers()
    waitForCompletion(async () => {
        await testHttpClient()
        await testFetchUtility()
        await testProxy() // For proxy tests: start proxy with ./run-proxy-server.sh
        await testStringReaderUtf8Boundary()
        // All WebSocket suites below share one unified test server: npm run ws:server
        // Endpoints: /echo /fragmentation /creative /race
        await testWebSocket() // /echo
        await testWebSocketFragmentation() // /fragmentation
        await testWebSocketHandshakeRace() // /echo
        await testWebSocketPrebufferRace() // /race
        await testStressConcurrentOpenClose() // Stress test for concurrent open/close
        await testShutdownRaceStress() // Stress test for shutdown race condition (SIGSEGV)
        await testWebSocketCreative() // /creative
        console.log("[TEST] All tests completed successfully")
    })
    // HttpClient's Dispatcher keeps its EAWorker threads alive after shutdown (quitting them
    // would hang on a blocked I/O coroutine), and the runtime no longer exits while user
    // workers live, so terminate explicitly once the suite finishes.
    new StdProcess.ProcessManager().exit(0)
}
