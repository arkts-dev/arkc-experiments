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

import { Assembler as AssemblerPeer } from "./generated"
import { DirectBuffer } from "arktsx.io"

// Assemble pandasm (.pa) textual assembly into an .abc bytecode file.
// Returns a DirectBuffer holding the .abc bytes (caller must close() it).
export function assemble(paSource: string): DirectBuffer {
    const peer = AssemblerPeer.create()
    const size = peer.assemble(paSource)
    if (size < 0) {
        throw new Error(`assemble failed: ${peer.lastError()}`)
    }
    const buf = new DirectBuffer(size)
    peer.getOutput(buf.address(), size)
    return buf
}
