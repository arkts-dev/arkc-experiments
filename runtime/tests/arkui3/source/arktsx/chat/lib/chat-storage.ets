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

import { readFileSync, writeFileSync, readFileBinarySync, writeBufferToFile, ensureDirSync, existsSync, DirectBuffer } from 'arktsx.io'
import { getStorageDirectory } from 'arktsx.ui'
import { Dir } from 'arktsx.libc'
import { HttpClient, BinaryReader, RequestOptions } from 'arktsx.http-client'
import {
    ChatMessage, ChatMessageType,
    chatMessageTypeName, chatMessageTypeFromName,
    cacheImagePainterFromFile,
} from './chat'

export interface ChatSummary {
    filename: string
    timestamp: number
    messageCount: int
    firstQuery: string
}

interface SerializedMessage {
    id: int
    type: string
    text: string
    surfaceId: string | undefined
    imageMedia: string | undefined
    audioMedia: string | undefined
    inboundTraffic: string | undefined
}

class SerializedMessageImpl implements SerializedMessage {
    id: int
    type: string
    text: string
    surfaceId: string | undefined
    imageMedia: string | undefined
    audioMedia: string | undefined
    inboundTraffic: string | undefined
    constructor(id: int, type: string, text: string) {
        this.id = id
        this.type = type
        this.text = text
        this.surfaceId = undefined
        this.imageMedia = undefined
        this.audioMedia = undefined
        this.inboundTraffic = undefined
    }
}

interface ChatFile {
    version: int
    timestamp: number
    messages: SerializedMessage[]
}

class ChatFileImpl implements ChatFile {
    version: int
    timestamp: number
    messages: SerializedMessage[]
    constructor(version: int, timestamp: number, messages: SerializedMessage[]) {
        this.version = version
        this.timestamp = timestamp
        this.messages = messages
    }
}

function copyFileSync(srcPath: string, dstPath: string): void {
    const buffer = readFileBinarySync(srcPath)
    try {
        writeBufferToFile(dstPath, buffer)
    } finally {
        buffer.close()
    }
}

function fileExtension(path: string): string {
    const lastDot = path.lastIndexOf(".")
    if (lastDot < 0) return "bin"
    return path.substring(lastDot + 1).toLowerCase()
}

function isRegularFilePath(path: string): boolean {
    if (path.endsWith("/")) return false
    const lastDot = path.lastIndexOf(".")
    if (lastDot < 0) return false
    const lastSlash = path.lastIndexOf("/")
    if (lastSlash >= 0 && lastDot < lastSlash) return false
    const ext = path.substring(lastDot + 1).toLowerCase()
    if (ext.length < 1 || ext.length > 6) return false
    return existsSync(path)
}

function extractFirstQuery(msgsElem: jsonx.JsonElement | undefined): string {
    if (msgsElem === undefined || msgsElem.jsonType !== jsonx.JsonType.JsonArray) return ""
    const arr = msgsElem.asArray()
    for (let i = 0; i < arr.length; i++) {
        const entry = arr[i]
        if (entry.jsonType !== jsonx.JsonType.JsonObject) continue
        const typeElem = entry.tryGetElement("type")
        if (typeElem !== undefined && typeElem.jsonType === jsonx.JsonType.JsonString && typeElem.asString() === "Request") {
            const textElem = entry.tryGetElement("text")
            if (textElem !== undefined && textElem.jsonType === jsonx.JsonType.JsonString) {
                const text = textElem.asString()
                if (text.length > 60) return text.substring(0, 57) + "..."
                return text
            }
        }
    }
    return ""
}

/**
 * A remote artifact URL found in a message's surface traffic, together with the
 * element that references it. The element keeps the remote URL until a local
 * copy has actually been stored.
 */
class PendingDownload {
    readonly url: string
    readonly elem: jsonx.JsonElement
    readonly baseName: string
    constructor(url: string, elem: jsonx.JsonElement, baseName: string) {
        this.url = url
        this.elem = elem
        this.baseName = baseName
    }
}

/** A message's parsed traffic, kept so its serialized form can be rebuilt. */
class TrafficLink {
    readonly entry: SerializedMessage
    readonly elements: jsonx.JsonElement[]
    constructor(entry: SerializedMessage, elements: jsonx.JsonElement[]) {
        this.entry = entry
        this.elements = elements
    }
}

function trafficLines(elements: jsonx.JsonElement[]): string {
    const lines: string[] = []
    for (let i = 0; i < elements.length; i++) {
        lines.push(JSON.stringifyJsonElement(elements[i]))
    }
    return lines.join('\n')
}

/**
 * Image format of the served bytes. The URL suffix is not authoritative — the
 * artifact endpoint serves JPEG under .png names — so the extension written to
 * the media dir comes from the magic bytes. Returns "" for anything that is not
 * an image: an error body must never be stored as one.
 */
function sniffImageExtension(buf: DirectBuffer): string {
    const n = buf.length()
    if (n < 4) return ""
    const b0 = buf.readInt8(0) & 0xFF
    const b1 = buf.readInt8(1) & 0xFF
    const b2 = buf.readInt8(2) & 0xFF
    const b3 = buf.readInt8(3) & 0xFF
    if (b0 === 0xFF && b1 === 0xD8 && b2 === 0xFF) return "jpg"
    if (b0 === 0x89 && b1 === 0x50 && b2 === 0x4E && b3 === 0x47) return "png"
    if (b0 === 0x47 && b1 === 0x49 && b2 === 0x46 && b3 === 0x38) return "gif"
    if (b0 === 0x42 && b1 === 0x4D) return "bmp"
    if (n >= 12 && b0 === 0x52 && b1 === 0x49 && b2 === 0x46 && b3 === 0x46
        && (buf.readInt8(8) & 0xFF) === 0x57 && (buf.readInt8(9) & 0xFF) === 0x45
        && (buf.readInt8(10) & 0xFF) === 0x42 && (buf.readInt8(11) & 0xFF) === 0x50) return "webp"
    return ""
}

function collectArtifactUrls(elem: jsonx.JsonElement, msgId: int, timestamp: number, urlIndex: int[], pending: PendingDownload[]): void {
    if (elem.jsonType !== jsonx.JsonType.JsonObject) return

    // Check "url" field on this object
    const urlElem = elem.tryGetElement("url")
    if (urlElem !== undefined && urlElem.jsonType === jsonx.JsonType.JsonString) {
        const url = urlElem.asString()
        if (url.startsWith("http://") || url.startsWith("https://")) {
            const baseName = `traffic-${msgId}-${urlIndex[0]}-${timestamp}`
            pending.push(new PendingDownload(url, elem, baseName))
            urlIndex[0]++
        }
    }

    // Recurse into known A2UI protocol fields: updateComponents.components
    const ucElem = elem.tryGetElement("updateComponents")
    if (ucElem !== undefined && ucElem.jsonType === jsonx.JsonType.JsonObject) {
        const compsElem = ucElem.tryGetElement("components")
        if (compsElem !== undefined && compsElem.jsonType === jsonx.JsonType.JsonArray) {
            const arr = compsElem.asArray()
            for (let i = 0; i < arr.length; i++) {
                collectArtifactUrls(arr[i], msgId, timestamp, urlIndex, pending)
            }
        }
    }

    // Recurse into "children" arrays
    const childrenElem = elem.tryGetElement("children")
    if (childrenElem !== undefined && childrenElem.jsonType === jsonx.JsonType.JsonArray) {
        const arr = childrenElem.asArray()
        for (let i = 0; i < arr.length; i++) {
            collectArtifactUrls(arr[i], msgId, timestamp, urlIndex, pending)
        }
    }
}

/**
 * Fetch one artifact into the media dir and return its path, or "" when nothing
 * usable was served. A non-200 status or a body that is not an image is a
 * failure, not content: storing it would leave the chat pointing at an error
 * page (the artifact endpoint answers 404 "Session not found" for a session the
 * server no longer knows) and the original URL would be gone for good.
 */
function downloadArtifact(httpClient: HttpClient, mediaDir: string, item: PendingDownload): Promise<string> {
    const download = async (): Promise<string> => {
        try {
            // Bounded so one unreachable artifact cannot stall the pass for the rest.
            const options: RequestOptions = { timeout: 20000, connectTimeout: 5000 }
            const response = await httpClient.GetBinary(item.url, options)
            const reader = response.reader
            const chunk = new DirectBuffer(65536)
            const chunks: DirectBuffer[] = []
            const chunkSizes: int[] = []
            let totalSize = 0
            while (true) {
                const read = await reader.read(chunk, 0)
                if (read === 0) break
                const copy = new DirectBuffer(read)
                copy.copyFrom(chunk, 0, 0, read)
                chunks.push(copy)
                chunkSizes.push(read)
                totalSize += read
            }
            chunk.close()
            await reader.close()
            // The status is only populated once the transfer has completed.
            const status = await response.getStatusCode()
            const combined = new DirectBuffer(totalSize)
            let offset = 0
            for (let i = 0; i < chunks.length; i++) {
                combined.copyFrom(chunks[i], 0, offset, chunkSizes[i])
                chunks[i].close()
                offset += chunkSizes[i]
            }
            if (status !== 200) {
                console.error(`[ChatStorage] Artifact rejected: HTTP ${status} (${totalSize} bytes) from ${item.url.substring(0, 100)}`)
                combined.close()
                return ""
            }
            const ext = sniffImageExtension(combined)
            if (ext.length === 0) {
                console.error(`[ChatStorage] Artifact rejected: not an image (${totalSize} bytes) from ${item.url.substring(0, 100)}`)
                combined.close()
                return ""
            }
            const localPath = mediaDir + "/" + item.baseName + "." + ext
            writeBufferToFile(localPath, combined)
            combined.close()
            console.log(`[ChatStorage] Stored ${totalSize} bytes: ${localPath}`)
            return localPath
        } catch (e) {
            console.error(`[ChatStorage] Download failed ${item.url.substring(0, 100)}: ${e}`)
            return ""
        }
    }
    return download()
}

export class ChatStorage {
    private readonly chatsDir: string
    private readonly mediaDir: string
    private readonly httpClient: HttpClient

    constructor(appName: string, httpClient: HttpClient) {
        const storageDir = getStorageDirectory(appName)
        this.chatsDir = storageDir + "/chats"
        this.mediaDir = this.chatsDir + "/media"
        this.httpClient = httpClient
        console.log(`[ChatStorage] appName="${appName}", chatsDir="${this.chatsDir}"`)
    }

    saveChat(messages: ReadonlyArray<ChatMessage>): string {
        console.log(`[ChatStorage.saveChat] messages=${messages.length}, chatsDir="${this.chatsDir}"`)
        if (messages.length === 0) return ""

        // Count serializable messages (skip Loading)
        let serializableCount = 0
        for (let i = 0; i < messages.length; i++) {
            if (messages[i].type !== ChatMessageType.Loading) {
                serializableCount++
            }
        }
        if (serializableCount === 0) return ""

        try {
            ensureDirSync(this.chatsDir)
            ensureDirSync(this.mediaDir)
        } catch (e) {
            console.error(`[ChatStorage] Failed to create directories at ${this.chatsDir}: ${e}`)
            return ""
        }

        const timestamp = Date.now()
        const serializedMessages: SerializedMessage[] = []
        const trafficLinks: TrafficLink[] = []
        const artifacts: PendingDownload[] = []

        for (let i = 0; i < messages.length; i++) {
            const msg = messages[i]
            if (msg.type === ChatMessageType.Loading) continue

            const serializableText = msg.getSerializableText()
            console.log(`[ChatStorage] msg ${msg.id} type=${chatMessageTypeName(msg.type)} text=${serializableText.length > 0 ? serializableText.length + " chars" : "empty"}`)
            const entry = new SerializedMessageImpl(msg.id, chatMessageTypeName(msg.type), msg.text)

            // Save surfaceId for UISurface messages
            if (msg.surfaceId.length > 0) {
                entry.surfaceId = msg.surfaceId
            }

            // Save inbound traffic. Remote artifact URLs are kept as they are and
            // only re-pointed at a local copy once one has actually been stored —
            // see materializeArtifacts.
            const traffic = msg.inboundTraffic
            if (traffic !== undefined && traffic.length > 0) {
                const pending: PendingDownload[] = []
                const urlIndex: int[] = [0]
                for (let t = 0; t < traffic.length; t++) {
                    collectArtifactUrls(traffic[t], msg.id, timestamp.toDouble(), urlIndex, pending)
                }
                entry.inboundTraffic = trafficLines(traffic)
                trafficLinks.push(new TrafficLink(entry, traffic))
                for (let d = 0; d < pending.length; d++) {
                    artifacts.push(pending[d])
                }
                if (pending.length > 0) {
                    console.log(`[ChatStorage] Queued ${pending.length} artifact URLs for msg ${msg.id}`)
                }
            }

            // Save accumulated text for text-stream responses
            if (msg.accumulatedText.length > 0 && msg.text.length === 0) {
                entry.text = msg.accumulatedText
            }

            // Copy image file to media directory
            if (msg.imagePath.length > 0 && existsSync(msg.imagePath)) {
                try {
                    const ext = fileExtension(msg.imagePath)
                    const mediaName = `msg-${msg.id}-${timestamp}.${ext}`
                    const mediaPath = this.mediaDir + "/" + mediaName
                    copyFileSync(msg.imagePath, mediaPath)
                    entry.imageMedia = mediaName
                    console.log(`[ChatStorage] Saved image: ${mediaName}`)
                } catch (e) {
                    console.error(`[ChatStorage] Failed to copy image from ${msg.imagePath}: ${e}`)
                }
            } else if (msg.imagePath.length > 0) {
                console.log(`[ChatStorage] Image file no longer exists: ${msg.imagePath}`)
            }

            // Copy audio file to media directory
            if (msg.audioPath.length > 0 && existsSync(msg.audioPath)) {
                try {
                    const ext = fileExtension(msg.audioPath)
                    const mediaName = `msg-${msg.id}-audio-${timestamp}.${ext}`
                    const mediaPath = this.mediaDir + "/" + mediaName
                    copyFileSync(msg.audioPath, mediaPath)
                    entry.audioMedia = mediaName
                    console.log(`[ChatStorage] Saved audio: ${mediaName}`)
                } catch (e) {
                    console.error(`[ChatStorage] Failed to copy audio from ${msg.audioPath}: ${e}`)
                }
            }

            serializedMessages.push(entry)
        }

        const chatFile = new ChatFileImpl(1, timestamp.toDouble(), serializedMessages)

        const filename = `chat-${timestamp}.json`
        const filePath = this.chatsDir + "/" + filename
        const json = JSON.stringify(chatFile, null, 2)
        writeFileSync(filePath, json)
        console.log(`[ChatStorage] Saved chat to ${filePath}`)
        if (artifacts.length > 0) {
            // The file written above is already valid — it keeps the remote URLs —
            // and is written again once some of the artifacts are local.
            this.materializeArtifacts(chatFile, filePath, trafficLinks, artifacts)
        }
        return filename
    }

    /**
     * Download the artifacts a saved chat references and re-point the traffic at
     * the local copies. Failures keep their original URL, so a chat saved while
     * the server was down or a session was gone still renders from the server
     * later instead of showing a broken file.
     */
    private materializeArtifacts(chatFile: ChatFileImpl, filePath: string, links: TrafficLink[], pending: PendingDownload[]): void {
        const materialize = async (): Promise<void> => {
            let stored = 0
            for (let i = 0; i < pending.length; i++) {
                const localPath = await downloadArtifact(this.httpClient, this.mediaDir, pending[i])
                if (localPath.length > 0) {
                    pending[i].elem.setElement("url", jsonx.JsonElement.createString(localPath))
                    stored++
                }
            }
            console.log(`[ChatStorage] Stored ${stored}/${pending.length} artifacts for ${filePath}`)
            if (stored === 0) return
            for (let i = 0; i < links.length; i++) {
                links[i].entry.inboundTraffic = trafficLines(links[i].elements)
            }
            try {
                writeFileSync(filePath, JSON.stringify(chatFile, null, 2))
                console.log(`[ChatStorage] Updated ${filePath} with ${stored} local artifact(s)`)
            } catch (e) {
                console.error(`[ChatStorage] Failed to update ${filePath}: ${e}`)
            }
        }
        materialize()
    }

    listChats(): ChatSummary[] {
        if (!existsSync(this.chatsDir)) return []

        const result: ChatSummary[] = []
        try {
            const dir = Dir.opendir(this.chatsDir)
            while (true) {
                const name = dir.readdir()
                if (name.length === 0) break
                if (!name.startsWith("chat-") || !name.endsWith(".json")) continue
                try {
                    const filePath = this.chatsDir + "/" + name
                    const content = readFileSync(filePath)
                    const element = JSON.parseJsonElement(content)
                    const tsElem = element.tryGetElement("timestamp")
                    const msgsElem = element.tryGetElement("messages")
                    const timestamp = tsElem !== undefined ? tsElem.asDouble() : 0.0
                    const messageCount = msgsElem !== undefined && msgsElem.jsonType === jsonx.JsonType.JsonArray
                        ? msgsElem.asArray().length : 0
                    const firstQuery = extractFirstQuery(msgsElem)
                    result.push({ filename: name, timestamp: timestamp, messageCount: messageCount, firstQuery: firstQuery })
                } catch (e) {
                    console.error(`[ChatStorage] Failed to parse ${name}: ${e}`)
                }
            }
            dir.closedir()
        } catch (e) {
            console.error(`[ChatStorage] Failed to list chats: ${e}`)
        }

        // Sort by timestamp descending (newest first)
        result.sort((a: ChatSummary, b: ChatSummary): int => {
            if (b.timestamp > a.timestamp) return 1
            if (b.timestamp < a.timestamp) return -1
            return 0
        })
        return result
    }

    loadChat(filename: string): ChatMessage[] {
        const filePath = this.chatsDir + "/" + filename
        const content = readFileSync(filePath)
        const element = JSON.parseJsonElement(content)

        const versionElem = element.tryGetElement("version")
        const msgsElem = element.tryGetElement("messages")
        if (msgsElem === undefined || msgsElem.jsonType !== jsonx.JsonType.JsonArray) {
            console.error(`[ChatStorage] Invalid chat file: ${filename}`)
            return []
        }

        const arr = msgsElem.asArray()
        const result: ChatMessage[] = []

        for (let i = 0; i < arr.length; i++) {
            const entry = arr[i]
            if (entry.jsonType !== jsonx.JsonType.JsonObject) continue

            const typeElem = entry.tryGetElement("type")
            const textElem = entry.tryGetElement("text")
            if (typeElem === undefined || textElem === undefined) continue

            const type = chatMessageTypeFromName(typeElem.asString())
            const text = textElem.asString()

            const msg = ChatMessage.create(type, text)

            // Set accumulatedText for Response messages so loaded text displays immediately
            if (type === ChatMessageType.Response && text.length > 0) {
                msg.accumulatedText = text
            }

            // Restore surfaceId
            const surfaceIdElem = entry.tryGetElement("surfaceId")
            if (surfaceIdElem !== undefined && surfaceIdElem.jsonType === jsonx.JsonType.JsonString) {
                msg.surfaceId = surfaceIdElem.asString()
            }

            // Restore inbound traffic for replay and re-save
            const trafficElem = entry.tryGetElement("inboundTraffic")
            if (trafficElem !== undefined && trafficElem.jsonType === jsonx.JsonType.JsonString) {
                const trafficStr = trafficElem.asString()
                if (trafficStr.length > 0) {
                    msg.restoreTraffic = trafficStr
                    // Also restore inboundTraffic array so re-save works
                    const trafficElements: jsonx.JsonElement[] = []
                    const lines = trafficStr.split('\n')
                    for (let j = 0; j < lines.length; j++) {
                        const line = lines[j].trim()
                        if (line.length === 0) continue
                        try {
                            trafficElements.push(JSON.parseJsonElement(line))
                        } catch (e) {
                            // skip malformed lines
                        }
                    }
                    if (trafficElements.length > 0) {
                        msg.inboundTraffic = trafficElements
                    }
                }
            }

            // Restore image from media directory
            const imageMediaElem = entry.tryGetElement("imageMedia")
            if (imageMediaElem !== undefined && imageMediaElem.jsonType === jsonx.JsonType.JsonString) {
                const mediaName = imageMediaElem.asString()
                if (mediaName.length > 0) {
                    const mediaPath = this.mediaDir + "/" + mediaName
                    if (isRegularFilePath(mediaPath)) {
                        const cacheKey = `restore-${msg.id}-${Date.now()}`
                        if (cacheImagePainterFromFile(mediaPath, cacheKey).length > 0) {
                            msg.imageData = cacheKey
                            msg.imagePath = mediaPath
                        }
                    }
                }
            }

            // Restore audio path
            const audioMediaElem = entry.tryGetElement("audioMedia")
            if (audioMediaElem !== undefined && audioMediaElem.jsonType === jsonx.JsonType.JsonString) {
                const mediaName = audioMediaElem.asString()
                if (mediaName.length > 0) {
                    const mediaPath = this.mediaDir + "/" + mediaName
                    if (existsSync(mediaPath)) {
                        msg.audioPath = mediaPath
                    }
                }
            }

            result.push(msg)
        }

        console.log(`[ChatStorage] Loaded ${result.length} messages from ${filename}`)
        return result
    }

    deleteChat(filename: string): void {
        const filePath = this.chatsDir + "/" + filename
        try {
            // Read the file to find media references and delete them
            const content = readFileSync(filePath)
            const element = JSON.parseJsonElement(content)
            const msgsElem = element.tryGetElement("messages")
            if (msgsElem !== undefined && msgsElem.jsonType === jsonx.JsonType.JsonArray) {
                const arr = msgsElem.asArray()
                for (let i = 0; i < arr.length; i++) {
                    this.deleteMediaFile(arr[i], "imageMedia")
                    this.deleteMediaFile(arr[i], "audioMedia")
                }
            }
            Dir.unlink(filePath)
            console.log(`[ChatStorage] Deleted chat: ${filename}`)
        } catch (e) {
            console.error(`[ChatStorage] Failed to delete ${filename}: ${e}`)
        }
    }

    private deleteMediaFile(entry: jsonx.JsonElement, field: string): void {
        const elem = entry.tryGetElement(field)
        if (elem !== undefined && elem.jsonType === jsonx.JsonType.JsonString) {
            const mediaPath = this.mediaDir + "/" + elem.asString()
            try {
                if (existsSync(mediaPath)) {
                    Dir.unlink(mediaPath)
                }
            } catch (e) {
                console.error(`[ChatStorage] Failed to delete media ${mediaPath}: ${e}`)
            }
        }
    }
}
