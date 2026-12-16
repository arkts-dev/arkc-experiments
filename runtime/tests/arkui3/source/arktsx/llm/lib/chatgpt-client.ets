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
import { Reader, JSONSSEReader, StringArrayReader } from 'arktsx.io'
import { SSEReader } from './readers'
import { LLMClient, LLMOptions, ChatRequest } from './llm-client'

/**
 * Base class for ChatGPT-compatible API clients.
 * Implements common logic for OpenAI/ChatGPT API format.
 */
export abstract class ChatGPTCompatibleClient extends LLMClient {
    constructor(httpClient: HttpClientInterface, options: LLMOptions) {
        super(httpClient, options)
    }

    /**
     * Send a message using ChatGPT-compatible API format.
     */
    async sendMessage(
        message: string,
        stream: boolean = false,
        onProgress?: (content: string) => void
    ): Promise<string> {
        this.checkShutdown()
        // A cancellation latches until cleared; without this reset a reused
        // client would fail every later request with "Request cancelled"
        // until some caller remembers resetCancellation().
        this.cancellationRequested = false

        const request = this.createChatRequest(message, stream)
        return this.sendChatRequest(request, onProgress)
    }

    /**
     * Send a message and return a Reader of raw response chunks.
     */
    async sendMessageReader(
        message: string,
        stream: boolean = false
    ): Promise<Reader<string>> {
        this.checkShutdown()
        this.cancellationRequested = false

        const request = this.createChatRequest(message, stream)
        return this.sendChatRequestReader(request)
    }

    /**
     * Create a ChatRequest with provider-specific defaults.
     * Must be implemented by subclasses.
     */
    protected abstract createChatRequest(message: string, stream: boolean): ChatRequest

    /**
     * Send a ChatRequest to ChatGPT-compatible API.
     * Handles both streaming and non-streaming responses.
     */
    protected async sendChatRequest(
        request: ChatRequest,
        onProgress?: (content: string) => void
    ): Promise<string> {
        this.checkShutdown()

        const requestBody = JSON.stringify(request)

        try {
            // Make HTTP request
            const response = await this.httpClient.request(this.options.apiUrl, "POST", {
                body: requestBody,
                headers: [
                    "Content-Type: application/json",
                    `Authorization: Bearer ${this.options.apiKey}`
                ],
                timeout: this.options.timeout,
                connectTimeout: this.options.connectTimeout
            })

            const reader = response.reader
            const getStatusCode = response.getStatusCode
            let responseBody = ""
            let fullContent = ""
            const stream = request.stream ?? false

            if (stream) {
                // For streaming, parse as SSE
                const jsonReader = new JSONSSEReader(reader)
                const sseReader = new SSEReader(jsonReader)

                // Read SSE content
                while (true) {
                    if (this.cancellationRequested) {
                        throw new Error("Request cancelled")
                    }
                    const chunkContent = await sseReader.read()
                    if (chunkContent === undefined) {
                        break  // EOF
                    }
                    fullContent += chunkContent
                    this.safeCallProgress(onProgress, fullContent)
                }

                // After SSE EOF, check if we got any content
                if (fullContent.length === 0) {
                    // No SSE content extracted - might be an error response
                    // Read any remaining data for error parsing
                    while (true) {
                        if (this.cancellationRequested) {
                            throw new Error("Request cancelled")
                        }
                        const chunk = await reader.read()
                        if (chunk == undefined) {
                            break
                        }
                        responseBody += chunk
                    }
                }
            } else {
                // Non-streaming: read entire response body
                while (true) {
                    if (this.cancellationRequested) {
                        throw new Error("Request cancelled")
                    }
                    const chunk = await reader.read()
                    if (chunk == undefined) {
                        break
                    }
                    responseBody += chunk
                }
            }

            // Check status code
            const statusCode = await getStatusCode()
            if (statusCode < 200 || statusCode >= 300) {
                this.handleErrorResponse(statusCode, responseBody)
            }

            // Parse successful response
            return this.parseResponse(stream, fullContent, responseBody)

        } catch (error) {
            if (this.cancellationRequested) {
                throw new Error("Request cancelled")
            }
            // Catch parameter is statically Error (nothing else is thrown in
            // this stack), so no instanceof check is needed.
            // Check if it's already an API error
            if (error.message.startsWith("Error: HTTP")) {
                throw error
            }
            // Handle network errors
            const networkError = this.handleNetworkError(error)
            throw networkError
        }
    }

    /**
     * Send a ChatRequest and return a Reader of extracted content strings.
     * For streaming responses, returns a Reader<string> that yields content chunks.
     * For non-streaming responses, returns a Reader<string> that yields the full content as a single string.
     * Caller is responsible for reading and handling errors.
     */
    protected async sendChatRequestReader(
        request: ChatRequest
    ): Promise<Reader<string>> {
        this.checkShutdown()

        const requestBody = JSON.stringify(request)

        try {
            // Make HTTP request
            const response = await this.httpClient.request(this.options.apiUrl, "POST", {
                body: requestBody,
                headers: [
                    "Content-Type: application/json",
                    `Authorization: Bearer ${this.options.apiKey}`
                ],
                timeout: this.options.timeout,
                connectTimeout: this.options.connectTimeout
            })

            const reader = response.reader
            const getStatusCode = response.getStatusCode

            // HTTP success - return appropriate reader based on streaming mode.
            const stream = request.stream ?? false
            if (stream) {
                // For streaming, parse SSE and extract content strings. Do NOT
                // eagerly await getStatusCode() here — that blocks the response
                // body and starves the SSE reader.
                const jsonReader = new JSONSSEReader(reader)
                const sseReader = new SSEReader(jsonReader)
                return sseReader
            } else {
                // Read entire response body
                let responseBody = ""
                while (true) {
                    if (this.cancellationRequested) {
                        throw new Error("Request cancelled")
                    }
                    const chunk = await reader.read()
                    if (chunk === undefined) break
                    responseBody += chunk
                }
                const statusCode = await getStatusCode()
                if (statusCode < 200 || statusCode >= 300) {
                    this.handleErrorResponse(statusCode, responseBody)
                }
                // Parse JSON and extract content
                const rootElement = JSON.parseJsonElement(responseBody)
                const choicesElem = rootElement.tryGetElement("choices")
                if (choicesElem === undefined || choicesElem.jsonType !== jsonx.JsonType.JsonArray) {
                    throw new Error("Error: Unexpected response format from API")
                }
                const choicesArray = choicesElem.asArray()
                if (choicesArray.length === 0) {
                    throw new Error("Error: No choices in API response")
                }
                const firstChoice = choicesArray[0]
                if (firstChoice.jsonType !== jsonx.JsonType.JsonObject) {
                    throw new Error("Error: Invalid choice format")
                }
                const messageElem = firstChoice.tryGetElement("message")
                if (messageElem === undefined || messageElem.jsonType !== jsonx.JsonType.JsonObject) {
                    throw new Error("Error: Missing message in choice")
                }
                const contentElem = messageElem.tryGetElement("content")
                if (contentElem === undefined || contentElem.jsonType !== jsonx.JsonType.JsonString) {
                    throw new Error("Error: Missing content in message")
                }
                const content = contentElem.asString()
                // Return a reader that yields the content as a single string
                return new StringArrayReader([content])
            }

        } catch (error) {
            if (this.cancellationRequested) {
                throw new Error("Request cancelled")
            }
            // Catch parameter is statically Error (nothing else is thrown in
            // this stack), so no instanceof check is needed.
            // Check if it's already an API error
            if (error.message.startsWith("Error: HTTP")) {
                throw error
            }
            // Handle network errors
            const networkError = this.handleNetworkError(error)
            throw networkError
        }
    }

    /**
     * Handle error response from API.
     * @throws Error with appropriate message
     */
    private handleErrorResponse(statusCode: number, responseBody: string): void {
        // Try to parse error message from JSON
        try {
            const errorElement = JSON.parseJsonElement(responseBody)
            const errorObj = errorElement.tryGetElement("error")
            if (errorObj !== undefined) {
                const messageElem = errorObj.tryGetElement("message")
                if (messageElem !== undefined && messageElem.jsonType === jsonx.JsonType.JsonString) {
                    throw new Error(`Error: ${messageElem.asString()}`)
                }
            }
        } catch (e) {
            // Not JSON error, continue to generic error handling
        }

        // If not JSON error, check if response contains HTML
        if (responseBody.includes("<html") || responseBody.includes("<!DOCTYPE")) {
            throw new Error(`Error: HTTP ${statusCode} - Server returned HTML page (likely authentication error)`)
        }

        // Provide specific error messages for common HTTP status codes
        let errorMessage = `Error: HTTP ${statusCode}`
        switch (statusCode) {
            case 401:
                errorMessage = "Error: Authentication failed (401 Unauthorized). Please check your API key."
                break
            case 403:
                errorMessage = "Error: Access forbidden (403 Forbidden). Your API key may not have permission."
                break
            case 404:
                errorMessage = "Error: API endpoint not found (404 Not Found)."
                break
            case 429:
                errorMessage = "Error: Rate limit exceeded (429 Too Many Requests). Please wait before trying again."
                break
            case 500:
            case 502:
            case 503:
            case 504:
                errorMessage = `Error: Server error (${statusCode}). The API server may be experiencing issues.`
                break
            default:
                // Include first 100 chars of response for debugging
                const preview = responseBody.substring(0, 100)
                if (preview.length > 0) {
                    errorMessage = `Error: HTTP ${statusCode} - ${preview}${responseBody.length > 100 ? "..." : ""}`
                }
        }

        throw new Error(errorMessage)
    }

    /**
     * Parse successful API response.
     */
    private parseResponse(
        stream: boolean,
        fullContent: string,
        responseBody: string
    ): string {
        try {
            if (stream) {
                // Content already extracted via SSEReader
                if (fullContent.length === 0) {
                    throw new Error("Error: No content extracted from streaming response")
                }
                return fullContent
            } else {
                // Parse single JSON response
                const rootElement = JSON.parseJsonElement(responseBody)
                // Navigate to choices[0].message.content
                const choicesElem = rootElement.tryGetElement("choices")
                if (choicesElem === undefined || choicesElem.jsonType !== jsonx.JsonType.JsonArray) {
                    throw new Error("Error: Unexpected response format from API")
                }
                const choicesArray = choicesElem.asArray()
                if (choicesArray.length === 0) {
                    throw new Error("Error: No choices in API response")
                }
                const firstChoice = choicesArray[0]
                if (firstChoice.jsonType !== jsonx.JsonType.JsonObject) {
                    throw new Error("Error: Invalid choice format")
                }
                const messageElem = firstChoice.tryGetElement("message")
                if (messageElem === undefined || messageElem.jsonType !== jsonx.JsonType.JsonObject) {
                    throw new Error("Error: Missing message in choice")
                }
                const contentElem = messageElem.tryGetElement("content")
                if (contentElem === undefined || contentElem.jsonType !== jsonx.JsonType.JsonString) {
                    throw new Error("Error: Missing content in message")
                }
                return contentElem.asString()
            }
        } catch (e) {
            // Catch parameter is statically Error; rethrow as-is.
            throw e
        }
    }

    /**
     * Handle network/connection errors.
     */
    private handleNetworkError(error: Error): Error {
        const message = error.message
        let errorMsg = message.length != 0 ? message : "Unknown error occurred"
        // If error is cancellation, return original error
        if (errorMsg.includes("Request cancelled")) {
            return error
        }

        // Check for common error patterns
        if (errorMsg.includes("Failed to connect") || errorMsg.includes("Network error") ||
            errorMsg.includes("Connection refused") || errorMsg.includes("ENETUNREACH")) {
            return new Error("Error: Network connection failed. Please check your internet connection.")
        } else if (errorMsg.includes("timeout") || errorMsg.includes("timed out")) {
            return new Error("Error: Request timed out. The server may be slow or unavailable.")
        } else if (errorMsg.includes("DNS") || errorMsg.includes("hostname")) {
            return new Error("Error: Could not resolve server address. Please check your network connection.")
        } else {
            return new Error(`Error: ${errorMsg}`)
        }
    }
}
