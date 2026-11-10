/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import { ChatMessage, ChatMessageType, chatMessageTypeName, chatMessageTypeFromName } from "arktsx.chat"
import { ChatStorage, ChatSummary } from "arktsx.chat"
import { HttpClient } from "arktsx.http-client"
import { Assert, suite, test } from "@koalaui/harness"

export function main(): void {
    suite("ChatStorage") {
        test("chatMessageTypeName returns correct names") {
            Assert.equal(chatMessageTypeName(ChatMessageType.Request), "Request")
            Assert.equal(chatMessageTypeName(ChatMessageType.Response), "Response")
            Assert.equal(chatMessageTypeName(ChatMessageType.Error), "Error")
            Assert.equal(chatMessageTypeName(ChatMessageType.Loading), "Loading")
            Assert.equal(chatMessageTypeName(ChatMessageType.UISurface), "UISurface")
        }

        test("chatMessageTypeFromName round-trips") {
            Assert.equal(chatMessageTypeFromName("Request"), ChatMessageType.Request)
            Assert.equal(chatMessageTypeFromName("Response"), ChatMessageType.Response)
            Assert.equal(chatMessageTypeFromName("Error"), ChatMessageType.Error)
            Assert.equal(chatMessageTypeFromName("Loading"), ChatMessageType.Loading)
            Assert.equal(chatMessageTypeFromName("UISurface"), ChatMessageType.UISurface)
            Assert.equal(chatMessageTypeFromName("Unknown"), ChatMessageType.Response)
        }

        test("ChatMessage.getSerializableText") {
            const req = ChatMessage.create(ChatMessageType.Request, "Hello")
            Assert.equal(req.getSerializableText(), "Hello")

            const resp = ChatMessage.create(ChatMessageType.Response, "")
            resp.accumulatedText = "streamed text here"
            Assert.equal(resp.getSerializableText(), "streamed text here")

            const resp2 = ChatMessage.create(ChatMessageType.Response, "direct text")
            Assert.equal(resp2.getSerializableText(), "direct text")

            const empty = ChatMessage.create(ChatMessageType.UISurface, "")
            Assert.equal(empty.getSerializableText(), "")
        }

        test("save and load chat round-trip") {
            const httpClient = new HttpClient()
            const storage = new ChatStorage("TestChatApp", httpClient)

            const messages: ChatMessage[] = []
            const req1 = ChatMessage.create(ChatMessageType.Request, "Tell me a story")
            messages.push(req1)
            const resp1 = ChatMessage.create(ChatMessageType.Response, "")
            resp1.accumulatedText = "Once upon a time, there was a brave knight."
            messages.push(resp1)
            const req2 = ChatMessage.create(ChatMessageType.Request, "What happened next?")
            messages.push(req2)
            const resp2 = ChatMessage.create(ChatMessageType.Response, "")
            resp2.accumulatedText = "The knight found a magical sword."
            messages.push(resp2)

            const filename = storage.saveChat(messages)
            Assert.isTrue(filename.length > 0)
            Assert.isTrue(filename.startsWith("chat-"))
            Assert.isTrue(filename.endsWith(".json"))

            const chats = storage.listChats()
            Assert.isTrue(chats.length >= 1)
            let found = false
            for (let i = 0; i < chats.length; i++) {
                const chat: ChatSummary = chats[i]
                if (chat.filename === filename) {
                    found = true
                    Assert.equal(chat.messageCount, 4)
                    Assert.equal(chat.firstQuery, "Tell me a story")
                    break
                }
            }
            Assert.isTrue(found)

            const loaded = storage.loadChat(filename)
            Assert.equal(loaded.length, 4)
            Assert.equal(loaded[0].type, ChatMessageType.Request)
            Assert.equal(loaded[0].text, "Tell me a story")
            Assert.equal(loaded[1].type, ChatMessageType.Response)
            Assert.equal(loaded[1].text, "Once upon a time, there was a brave knight.")
            Assert.equal(loaded[2].type, ChatMessageType.Request)
            Assert.equal(loaded[2].text, "What happened next?")
            Assert.equal(loaded[3].type, ChatMessageType.Response)
            Assert.equal(loaded[3].text, "The knight found a magical sword.")

            storage.deleteChat(filename)
            const afterDelete = storage.listChats()
            let stillExists = false
            for (let i = 0; i < afterDelete.length; i++) {
                if (afterDelete[i].filename === filename) {
                    stillExists = true
                    break
                }
            }
            Assert.isTrue(!stillExists)

            httpClient.shutdown()
        }

        test("save empty or loading-only chat returns empty filename") {
            const httpClient = new HttpClient()
            const storage = new ChatStorage("TestChatApp", httpClient)
            const emptyMessages: ChatMessage[] = []
            Assert.equal(storage.saveChat(emptyMessages), "")

            const loadingMsg = ChatMessage.create(ChatMessageType.Loading, "")
            Assert.equal(storage.saveChat([loadingMsg]), "")

            httpClient.shutdown()
        }

        test("save and load preserves UISurface type") {
            const httpClient = new HttpClient()
            const storage = new ChatStorage("TestChatApp", httpClient)

            const messages: ChatMessage[] = []
            messages.push(ChatMessage.create(ChatMessageType.Request, "Hello"))
            const uiMsg = ChatMessage.create(ChatMessageType.UISurface, "")
            uiMsg.accumulatedText = "UI rendered content"
            messages.push(uiMsg)

            const filename = storage.saveChat(messages)
            Assert.isTrue(filename.length > 0)

            const loaded = storage.loadChat(filename)
            Assert.equal(loaded.length, 2)
            Assert.equal(loaded[1].type, ChatMessageType.UISurface)
            Assert.equal(loaded[1].text, "UI rendered content")

            storage.deleteChat(filename)
            httpClient.shutdown()
        }

        test("new message IDs advance past loaded ones") {
            const httpClient = new HttpClient()
            const storage = new ChatStorage("TestChatApp", httpClient)

            const messages: ChatMessage[] = []
            messages.push(ChatMessage.create(ChatMessageType.Request, "msg 0"))
            const resp = ChatMessage.create(ChatMessageType.Response, "")
            resp.accumulatedText = "reply 0"
            messages.push(resp)

            const filename = storage.saveChat(messages)
            const loaded = storage.loadChat(filename)
            Assert.equal(loaded.length, 2)

            const nextMsg = ChatMessage.create(ChatMessageType.Request, "after load")
            Assert.isTrue(nextMsg.id > loaded[loaded.length - 1].id)

            storage.deleteChat(filename)
            httpClient.shutdown()
        }
    }
}
