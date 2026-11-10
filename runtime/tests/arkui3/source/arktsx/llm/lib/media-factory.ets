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
import { AIConfig, LLMDescriptor, llmVendorResolverKey } from './config'
import {
    MediaCapability,
    MediaGenerationClient,
    MediaGenerationOptions,
    UnsupportedMediaCapabilityError,
} from './media-client'
import { ImageGenerationClient } from './image-generation-client'
import { OpenAISpeechClient, GlmVoiceSpeechClient } from './speech-client'
import { VideoGenerationClient } from './video-client'
import { OpenAITranscriptionClient } from './transcription-client'
import { YandexTtsClient, YandexAsrClient } from './yandex-speech-client'
import { YandexArtClient } from './yandex-art-client'
import { GlmVideoClient } from './glm-video-client'
import {
    getImageGenEndpointForProvider,
    getImageGenModelForProvider,
    getTtsEndpointForProvider,
    getTtsModelForProvider,
    getVideoEndpointForProvider,
    getVideoModelForProvider,
    getAsrEndpointForProvider,
    getAsrModelForProvider,
} from './utils'

export class MediaProviderConfig {
    provider: string = ""
    apiKey: string = ""
    imageModel?: string
    speechModel?: string
    videoModel?: string
    transcriptionModel?: string
    imageEndpoint?: string
    speechEndpoint?: string
    videoEndpoint?: string
    transcriptionEndpoint?: string
    folderId: string = ""
    timeout: int = 600000
    connectTimeout: int = 60000
}

/**
 * Maps an AIConfig (and the descriptor selecting the capability slot) to a
 * MediaProviderConfig, filling every slot's model/endpoint so the factory picks
 * the one it needs. provider/apiKey honour the descriptor's per-slot override
 * via vendorFor/keyFor. Shared by @arktsx/tts, @arktsx/asr and AIController.
 */
export function mediaProviderConfigFor(config: AIConfig, descriptor: LLMDescriptor): MediaProviderConfig {
    const result = new MediaProviderConfig()
    result.provider = llmVendorResolverKey(config.vendorFor(descriptor))
    result.apiKey = config.keyFor(descriptor)
    result.imageModel = config.imageGeneration.model
    result.speechModel = config.textToSpeech.model
    result.videoModel = config.video.model
    result.transcriptionModel = config.speechToText.model
    result.imageEndpoint = config.imageGeneration.endpoint
    result.speechEndpoint = config.textToSpeech.endpoint
    result.videoEndpoint = config.video.endpoint
    result.transcriptionEndpoint = config.speechToText.endpoint
    result.folderId = config.folderId
    result.timeout = config.timeout
    result.connectTimeout = config.connectTimeout
    return result
}

export class MediaClientFactory {
    static createImageClient(config: MediaProviderConfig, httpClient: HttpClientInterface): MediaGenerationClient {
        const endpoint = resolveEndpoint(config.imageEndpoint, getImageGenEndpointForProvider(config.provider))
        if (endpoint.length === 0) {
            throw new UnsupportedMediaCapabilityError(config.provider, MediaCapability.IMAGE)
        }
        const options = buildOptions(config, endpoint, getImageGenModelForProvider(config.provider, config.imageModel))
        if (config.provider === "yandex") {
            return new YandexArtClient(httpClient, options)
        }
        return new ImageGenerationClient(httpClient, options)
    }

    static createSpeechClient(config: MediaProviderConfig, httpClient: HttpClientInterface): MediaGenerationClient {
        const endpoint = resolveEndpoint(config.speechEndpoint, getTtsEndpointForProvider(config.provider))
        if (endpoint.length === 0) {
            throw new UnsupportedMediaCapabilityError(config.provider, MediaCapability.SPEECH)
        }
        const options = buildOptions(config, endpoint, getTtsModelForProvider(config.provider, config.speechModel))
        if (config.provider === "glm") {
            return new GlmVoiceSpeechClient(httpClient, options)
        }
        if (config.provider === "yandex") {
            return new YandexTtsClient(httpClient, options)
        }
        return new OpenAISpeechClient(httpClient, options)
    }

    static createVideoClient(config: MediaProviderConfig, httpClient: HttpClientInterface): MediaGenerationClient {
        const endpoint = resolveEndpoint(config.videoEndpoint, getVideoEndpointForProvider(config.provider))
        if (endpoint.length === 0) {
            throw new UnsupportedMediaCapabilityError(config.provider, MediaCapability.VIDEO)
        }
        const options = buildOptions(config, endpoint, getVideoModelForProvider(config.provider, config.videoModel))
        if (config.provider === "glm") {
            return new GlmVideoClient(httpClient, options)
        }
        return new VideoGenerationClient(httpClient, options)
    }

    static createTranscriptionClient(config: MediaProviderConfig, httpClient: HttpClientInterface): MediaGenerationClient {
        const endpoint = resolveEndpoint(config.transcriptionEndpoint, getAsrEndpointForProvider(config.provider))
        if (endpoint.length === 0) {
            throw new UnsupportedMediaCapabilityError(config.provider, MediaCapability.SPEECH_TO_TEXT)
        }
        const options = buildOptions(config, endpoint, getAsrModelForProvider(config.provider, config.transcriptionModel))
        if (config.provider === "yandex") {
            return new YandexAsrClient(httpClient, options)
        }
        return new OpenAITranscriptionClient(httpClient, options)
    }
}

function resolveEndpoint(endpointOverride: string | undefined, resolved: string): string {
    if (endpointOverride !== undefined && endpointOverride.length > 0) {
        return endpointOverride
    }
    return resolved
}

function buildOptions(config: MediaProviderConfig, endpoint: string, model: string): MediaGenerationOptions {
    const options = new MediaGenerationOptions()
    options.apiKey = config.apiKey
    options.apiUrl = endpoint
    options.provider = config.provider
    options.model = model
    options.folderId = config.folderId
    options.timeout = config.timeout
    options.connectTimeout = config.connectTimeout
    return options
}
