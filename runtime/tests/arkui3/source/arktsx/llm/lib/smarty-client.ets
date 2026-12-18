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

import { HttpClientInterface } from 'arktsx.http-client'
import { ChatGPTCompatibleClient } from './chatgpt-client'
import { LLMOptions, ChatRequest } from './llm-client'
import { JSONSSEReader, Reader } from 'arktsx.io'
import { getLlmModelForProvider, getLlmEndpointForProvider } from './utils'

/**
 * SMARTY session information returned by proxy
 */
interface SmartySessionInfo {
    sessionId: string
    streamUrl: string
}

/**
 * LLM configuration for SMARTY proxy
 */
interface LLMParameters {
    temperature: number
    // @SuppressWarnings("optional-interface-property")
    max_tokens?: int
}

interface LLMConfig {
    endpoint: string
    key: string
    model: string      // fast model for routine tasks
    // @SuppressWarnings("optional-interface-property")
    smartModel?: string // smart model for complex tasks
    parameters: LLMParameters
}

interface SmartyUser {
    query: string
    // @SuppressWarnings("optional-interface-property")
    context?: string
}

interface SmartyRequestOptions {
    stream: boolean
    // @SuppressWarnings("optional-interface-property")
    respond?: string
}

interface SmartyRequest {
    llm: LLMConfig
    user: SmartyUser
    options: SmartyRequestOptions
    // @SuppressWarnings("optional-interface-property")
    sessionId?: string  // Optional: reuse existing session
}

/**
 * SMARTY client configuration
 */
export class SmartyOptions extends LLMOptions {
    // URL of the SMARTY proxy endpoint (e.g., http://localhost:4998/smarty)
    smartyEndpoint: string = ""
    // Response mode: "text" for plain text, "a2ui" for A2UI JSONL
    respondMode: string = "text"
    // Model used for complex/smart tasks (sent to smarty alongside model)
    smartModel: string = ""
    // Callback that returns current deixis context JSON (called at request time, not cached)
    deixisContextProvider: () => string = () => ""

    constructor(apiKey: string, apiUrl: string) {
        super()
        this.apiKey = apiKey
        this.apiUrl = apiUrl
    }
}

/**
 * SMARTY client wrapper for transparent proxying.
 * Proxies requests through SMARTY proxy server.
 * Extends ChatGPTCompatibleClient to reuse receiving logic.
 */
export class SmartyClient extends ChatGPTCompatibleClient {
    private smartyEndpoint: string
    private respondMode: string
    private deixisContextProvider: () => string
    private currentSessionId: string = ""  // Store session ID for chat history persistence

    constructor(httpClient: HttpClientInterface, options: SmartyOptions) {
        super(httpClient, options)
        // Ensure no trailing slash for proper URL concatenation
        this.smartyEndpoint = options.smartyEndpoint.endsWith('/') ?
            options.smartyEndpoint.substring(0, options.smartyEndpoint.length - 1) :
            options.smartyEndpoint
        const respondMode = options.respondMode
        this.respondMode = respondMode.length != 0 ? respondMode : "text"
        // @SuppressWarnings("implicit-truthiness")
        this.deixisContextProvider = options.deixisContextProvider || (() => "")
        console.error(`[SMARTY] Client created for proxy endpoint: ${this.smartyEndpoint}`)
    }

    /**
     * Update client options.
     */
    setOptions(options: SmartyOptions): void {
        super.setOptions(options)
        // Ensure no trailing slash for proper URL concatenation
        this.smartyEndpoint = options.smartyEndpoint.endsWith('/') ?
            options.smartyEndpoint.substring(0, options.smartyEndpoint.length - 1) :
            options.smartyEndpoint
        const respondMode = options.respondMode
        this.respondMode = respondMode.length != 0 ? respondMode : "text"
        // @SuppressWarnings("implicit-truthiness")
        this.deixisContextProvider = options.deixisContextProvider || (() => "")
    }

    /**
     * Create a ChatRequest with provider-specific defaults.
     * For SMARTY proxy, we still need to create a ChatRequest for the base class interface,
     * but sendChatRequest will override sending to use SMARTY proxy.
     */
    protected createChatRequest(message: string, stream: boolean): ChatRequest {
        const configuredProvider = this.options.provider
        const provider = configuredProvider.length != 0 ? configuredProvider : "deepseek"
        const model = getLlmModelForProvider(provider, this.options.model)

        const request = new ChatRequest()
        request.model = model
        request.messages = [{
            role: "user",
            content: message
        }]
        request.temperature = 0.7
        request.stream = stream
        return request
    }

    /**
     * Override sendChatRequest to send request through SMARTY proxy.
     * Reuses the receiving logic (SSE parsing) from base class.
     */
    protected async sendChatRequest(
        request: ChatRequest,
        onProgress?: (content: string) => void
    ): Promise<string> {
        this.checkShutdown()

        console.error(`[SMARTY] Sending request via SMARTY proxy`)

        // Convert ChatRequest to SMARTY proxy request
        const smartyRequest = this.createSmartyRequest(request)

        // Create session via POST /smarty
        console.error(`[SMARTY Client] Creating SMARTY session via POST to ${this.smartyEndpoint}`)
        const sessionInfo = await this.createSmartySession(smartyRequest)
        console.error(`[SMARTY Client] Session created: ${sessionInfo.sessionId}, stream URL: ${sessionInfo.streamUrl}`)

        // Store session ID for chat history persistence in subsequent requests
        this.currentSessionId = sessionInfo.sessionId
        console.error(`[SMARTY Client] Stored session ID for reuse: ${this.currentSessionId}`)

        // Connect to SSE stream using base class logic
        return await this.streamFromSmarty(sessionInfo.sessionId, sessionInfo.streamUrl, request.stream ?? false, onProgress)
    }

    /**
     * Convert ChatRequest to SMARTY proxy request
     */
    private createSmartyRequest(chatRequest: ChatRequest): SmartyRequest {
        const configuredProvider = this.options.provider
        const provider = configuredProvider.length != 0 ? configuredProvider : "deepseek"
        const model = getLlmModelForProvider(provider, this.options.model)
        // Set default endpoint based on provider (only used if apiUrl not set)
        const defaultEndpoint = getLlmEndpointForProvider(provider)

        // Extract LLM configuration from options
        const parameters: LLMParameters = {
            temperature: chatRequest.temperature ?? 0.7
        }
        if (chatRequest.max_tokens !== undefined) {
            parameters.max_tokens = chatRequest.max_tokens
        }
        const smartyOpts = this.options as SmartyOptions
        const apiUrl = this.options.apiUrl
        const llmConfig: LLMConfig = {
            endpoint: apiUrl.length > 0 ? apiUrl : defaultEndpoint,
            key: this.options.apiKey,
            model: model,
            parameters: parameters
        }
        if (smartyOpts.smartModel.length > 0) {
            llmConfig.smartModel = smartyOpts.smartModel
        }

        // Build request according to SmartProxyRequest interface
        const query = chatRequest.messages[0].content
        const user: SmartyUser = { query: query }
        const deixisCtx = this.deixisContextProvider()
        if (deixisCtx.length > 0) {
            user.context = deixisCtx
        }
        const smartyRequest: SmartyRequest = {
            llm: llmConfig,
            user: user,
            options: {
                stream: chatRequest.stream ?? false,
                respond: this.respondMode
            }
        }

        // Include sessionId for chat history persistence if we have one
        if (this.currentSessionId.length > 0) {
            smartyRequest.sessionId = this.currentSessionId
            console.error(`[SMARTY Client] Reusing session: ${this.currentSessionId}`)
        }

        return smartyRequest
    }

    /**
     * Create SMARTY session by POSTing to smartyEndpoint
     */
    private async createSmartySession(request: SmartyRequest): Promise<SmartySessionInfo> {
        const requestBody = JSON.stringify(request)

        const response = await this.httpClient.request(this.smartyEndpoint, "POST", {
            body: requestBody,
            headers: [
                "Content-Type: application/json"
                // Note: Authentication for SMARTY is handled at proxy level, not here
            ],
            timeout: this.options.timeout,
            connectTimeout: this.options.connectTimeout
        })

        const reader = response.reader

        // Read response body
        let responseBody = ""
        while (true) {
            if (this.cancellationRequested) throw new Error("Request cancelled")
            const chunk = await reader.read()
            if (chunk == undefined) {
                break
            }
            responseBody += chunk
        }

        const statusCode = await response.getStatusCode()
        if (statusCode < 200 || statusCode >= 300) {
            throw new Error(`SMARTY proxy error: HTTP ${statusCode} - ${responseBody.substring(0, 100)}`)
        }

        // Parse response JSON
        try {
            const rootElement = JSON.parseJsonElement(responseBody)
            const sessionIdElem = rootElement.tryGetElement("sessionId")

            if (sessionIdElem === undefined) {
                throw new Error("Invalid SMARTY response format: missing sessionId")
            }

            const sessionId = sessionIdElem.asString()

            // streamUrl may be provided explicitly or derived from sessionId
            const streamUrlElem = rootElement.tryGetElement("streamUrl")
            let streamUrl: string
            if (streamUrlElem !== undefined) {
                streamUrl = streamUrlElem.asString()
            } else {
                streamUrl = `/smarty/stream?sessionId=${sessionId}`
            }

            // If streamUrl is relative, make it absolute using smartyEndpoint base URL
            if (streamUrl.startsWith("/")) {
                const baseUrl = this.smartyEndpoint.substring(0, this.smartyEndpoint.lastIndexOf("/"))
                streamUrl = `${baseUrl}${streamUrl}`
            }

            return { sessionId, streamUrl } as SmartySessionInfo
        } catch (e) {
            throw new Error(`Failed to parse SMARTY response: ${e.message}`)
        }
    }

    /**
     * Stream from SMARTY SSE endpoint using base class receiving logic
     */
    private async streamFromSmarty(
        sessionId: string,
        streamUrl: string,
        stream: boolean,
        onProgress?: (content: string) => void
    ): Promise<string> {
        // For streaming requests, we need to handle SSE parsing
        if (stream) {
            return new Promise<string>((resolve, reject) => {
                this.currentReject = reject

                // Start streaming connection
                this.connectToSmartyStream(sessionId, streamUrl, onProgress, resolve, reject).catch(reject)
            })
        } else {
            // Non-streaming request - not currently supported by SMARTY proxy
            throw new Error("Non-streaming requests not supported by SMARTY proxy")
        }
    }

    /**
     * Connect to SMARTY SSE stream and process events using base class pattern
     */
    private async connectToSmartyStream(
        sessionId: string,
        streamUrl: string,
        onProgress: ((content: string) => void) | undefined,
        resolve: (content: string) => void,
        reject: (error: Throwable) => void
    ): Promise<void> {
        try {
            console.error(`[SMARTY Client] Connecting to stream URL: ${streamUrl} ${this.options.timeout} ${this.options.connectTimeout}`)
            const headers = [
                "Accept: text/event-stream",
                "Cache-Control: no-cache"
            ]
            if (this.respondMode === "a2ui") {
                headers.push("X-Respond: a2ui")
            }
            const response = await this.httpClient.request(streamUrl, "GET", {
                headers: headers,
                timeout: this.options.timeout,
                connectTimeout: this.options.connectTimeout
            })

            const reader = response.reader

            // Check HTTP status immediately
            let statusCode = await response.getStatusCode()
            if (statusCode != 0 && statusCode < 200 || statusCode >= 300) {
                throw new Error(`SMARTY stream HTTP error: ${statusCode}`)
            }
            console.error(`[SMARTY Client] Stream HTTP status: ${statusCode}`)

            // Use base class pattern for SSE reading
            // Note: We could call super.sendChatRequest with modified URL, but we need to handle
            // the two-step process (POST then GET). Instead, we replicate the SSE reading logic.
            // For now, we use the same pattern as ChatGPTCompatibleClient.sendChatRequest
            // but adapted for SMARTY proxy.

            // Process SSE stream using JSONSSEReader directly to handle both content and errors
            const jsonReader = new JSONSSEReader(reader)

            let fullContent = ""
            let chunkCount = 0
            while (true) {
                if (this.cancellationRequested) throw new Error("Request cancelled")
                chunkCount++
                const jsonElement = await jsonReader.read()
                if (jsonElement === undefined) {
                    console.error(`[SMARTY Client] EOF reached after ${chunkCount-1} chunks`)
                    break  // EOF
                }

                // Check for error field first (SMARTY proxy error format)
                const errorElem = jsonElement.tryGetElement("error")
                if (errorElem !== undefined && errorElem.jsonType === jsonx.JsonType.JsonObject) {
                    const errorTypeElem = errorElem.tryGetElement("type")
                    const errorMessageElem = errorElem.tryGetElement("message")
                    let errorType = "unknown_error"
                    if (errorTypeElem !== undefined && errorTypeElem.jsonType === jsonx.JsonType.JsonString) {
                        errorType = errorTypeElem.asString()
                    }
                    let errorMessage = "Unknown error"
                    if (errorMessageElem !== undefined && errorMessageElem.jsonType === jsonx.JsonType.JsonString) {
                        errorMessage = errorMessageElem.asString()
                    }
                    throw new Error(`SMARTY proxy error: ${errorType} - ${errorMessage}`)
                }

                // Check for OpenAI-compatible format (choices array with delta.content)
                const choicesElem = jsonElement.tryGetElement("choices")
                if (choicesElem !== undefined && choicesElem.jsonType === jsonx.JsonType.JsonArray) {
                    const choicesArray = choicesElem.asArray()
                    if (choicesArray.length > 0) {
                        const firstChoice = choicesArray[0]
                        if (firstChoice.jsonType === jsonx.JsonType.JsonObject) {
                            // Check for finish_reason - if non-null, stream is done
                            const finishReasonElem = firstChoice.tryGetElement("finish_reason")
                            if (finishReasonElem !== undefined && finishReasonElem.jsonType !== jsonx.JsonType.JsonNull) {
                                // finish_reason is not null (e.g., "stop", "length", etc.)
                                console.error(`[SMARTY Client] Received finish_reason: ${finishReasonElem.asString()}`)
                                break  // Stream completed normally
                            }

                            // Extract content from delta
                            const deltaElem = firstChoice.tryGetElement("delta")
                            if (deltaElem !== undefined && deltaElem.jsonType === jsonx.JsonType.JsonObject) {
                                const deltaContent = deltaElem.tryGetElement("content")
                                if (deltaContent !== undefined && deltaContent.jsonType === jsonx.JsonType.JsonString) {
                                    const extracted = deltaContent.asString()
                                    fullContent += extracted
                                    this.safeCallProgress(onProgress, fullContent)
                                    continue
                                }
                            }
                        }
                    }
                }

                // If we get here, the JSON element doesn't contain content or error we understand
                // Log only first few unrecognized elements to avoid spam
                if (chunkCount <= 3) {
                    console.error(`[SMARTY Client] [${chunkCount}] Skipping unrecognized JSON element`)
                }
            }

            // After SSE EOF, check if we got any content
            if (fullContent.length === 0) {
                // No SSE content extracted - might be an error response
                // Read any remaining data for error parsing
                let responseBody = ""
                while (true) {
                    if (this.cancellationRequested) throw new Error("Request cancelled")
                    const chunk = await reader.read()
                    if (chunk == undefined) {
                        break
                    }
                    responseBody += chunk
                }

                // Check status code now that headers should be available
                const statusCode = await response.getStatusCode()
                console.error(`[SMARTY Client] Stream HTTP status after EOF: ${statusCode}`)
                if (statusCode < 200 || statusCode >= 300) {
                    throw new Error(`SMARTY stream HTTP error ${statusCode}: ${responseBody.substring(0, 100)}. Check if SMARTY proxy server is running.`)
                }
                throw new Error(`No content from SMARTY stream: ${responseBody.substring(0, 100)}`)
            }

            // Successfully received content, verify status code is OK
            statusCode = await response.getStatusCode()
            if (statusCode < 200 || statusCode >= 300) {
                throw new Error(`SMARTY stream HTTP error ${statusCode} after receiving content`)
            }
            console.error(`[SMARTY Client] Stream connected successfully, status: ${statusCode}`)

            resolve(fullContent)
        } catch (error) {
            reject(error)
        } finally {
            this.currentReject = undefined
            this.cancellationRequested = false
        }
    }

    /**
     * Override sendChatRequestReader to return reader from SMARTY proxy stream.
     */
    protected async sendChatRequestReader(request: ChatRequest): Promise<Reader<string>> {
        this.checkShutdown()

        console.error(`[SMARTY] Sending request via SMARTY proxy (reader mode)`)

        // Convert ChatRequest to SMARTY proxy request
        const smartyRequest = this.createSmartyRequest(request)

        // Create session via POST /smarty
        console.error(`[SMARTY Client] Creating SMARTY session via POST to ${this.smartyEndpoint}`)
        const sessionInfo = await this.createSmartySession(smartyRequest)
        console.error(`[SMARTY Client] Session created: ${sessionInfo.sessionId}, stream URL: ${sessionInfo.streamUrl}`)

        // Store session ID for chat history persistence in subsequent requests
        this.currentSessionId = sessionInfo.sessionId
        console.error(`[SMARTY Client] Stored session ID for reuse: ${this.currentSessionId}`)

        // Connect to SSE stream and return the reader
        return await this.connectToSmartyStreamReader(sessionInfo.streamUrl)
    }

    /**
     * Connect to SMARTY SSE stream and return raw reader.
     */
    private async connectToSmartyStreamReader(streamUrl: string): Promise<Reader<string>> {
        try {
            console.error(`[SMARTY Client] Connecting to stream URL: ${streamUrl}`)
            const headers = [
                "Accept: text/event-stream",
                "Cache-Control: no-cache"
            ]
            if (this.respondMode === "a2ui") {
                headers.push("X-Respond: a2ui")
            }
            const response = await this.httpClient.request(streamUrl, "GET", {
                headers: headers,
                timeout: this.options.timeout,
                connectTimeout: this.options.connectTimeout
            })

            const reader = response.reader
            const getStatusCode = response.getStatusCode

            // Check HTTP status immediately
            const statusCode = await getStatusCode()
            if (statusCode != 0 && statusCode < 200 || statusCode >= 300) {
                throw new Error(`SMARTY stream HTTP error: ${statusCode}`)
            }
            console.error(`[SMARTY Client] Stream HTTP status: ${statusCode}`)

            // Return the raw reader - caller will read SSE lines
            return reader
        } catch (error) {
            console.error(`[SMARTY Client] Failed to connect to stream: ${error}`)
            throw error
        }
    }
}