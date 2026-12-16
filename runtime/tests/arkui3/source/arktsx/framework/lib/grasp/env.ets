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

import { Process, decodeURIComponentLenient } from "arktsx.io"

/**
 * grasp configuration parsed from environment variable
 */
export interface GraspConfig {
    name: string
    host: string
    port: number
    // @SuppressWarnings("optional-interface-property")
    authKey?: string
}

/**
 * Get GRASP_PROXY environment variable value
 * Returns the raw string value of GRASP_PROXY, or undefined if not set or empty
 */
export function getGraspProxyEnv(): string | undefined {
    const proxyEnv = Process.current().getEnv("GRASP_PROXY")
    if (proxyEnv.length === 0) {
        return undefined
    }
    return proxyEnv
}

/**
 * Get grasp authentication key from environment variable
 * Checks GRASP_AUTH_KEY, then AUTH_KEY
 * Returns undefined if not set or empty
 */
export function getGraspAuthKeyEnv(): string | undefined {
    const graspAuthKey = Process.current().getEnv("GRASP_AUTH_KEY")
    if (graspAuthKey.length > 0) {
        const trimmed = graspAuthKey.trim()
        if (trimmed.length > 0) {
            return trimmed
        }
    }
    const authKey = Process.current().getEnv("AUTH_KEY")
    if (authKey.length > 0) {
        const trimmed = authKey.trim()
        if (trimmed.length > 0) {
            return trimmed
        }
    }
    return undefined
}


/**
 * Parse query parameters from string (e.g., "?key=secret&foo=bar")
 * Returns a map of key-value pairs (decoded)
 */
function parseQueryParams(queryStr: string): Map<string, string> {
    const params = new Map<string, string>()
    if (queryStr.length === 0) {
        return params
    }
    // Remove leading ? or #
    let startIdx = 0
    if (queryStr.charAt(0).toString() === '?' || queryStr.charAt(0).toString() === '#') {
        startIdx = 1
    }
    const pairs = queryStr.substring(startIdx).split('&')
    for (const pair of pairs) {
        const eqIdx = pair.indexOf('=')
        if (eqIdx >= 0) {
            const key = decodeURIComponentLenient(pair.substring(0, eqIdx))
            const value = decodeURIComponentLenient(pair.substring(eqIdx + 1))
            params.set(key, value)
        } else if (pair.length > 0) {
            const key = decodeURIComponentLenient(pair)
            params.set(key, "")
        }
    }
    return params
}

/**
 * Parse grasp proxy string
 * Format: deviceName@host:port[?query]
 * Supported query parameters: key, auth, token (for authentication)
 * Returns undefined if invalid
 *
 * @param proxyEnv - The grasp proxy string (e.g., "myapp@localhost:3000?key=secret")
 */
export function parseGraspProxyString(proxyEnv: string): GraspConfig | undefined {
    if (proxyEnv.length === 0) {
        return undefined
    }

    // Parse "name[:key]@host:port" format, optionally followed by query parameters
    const atIdx = proxyEnv.indexOf("@")
    if (atIdx < 0) {
        return undefined
    }

    const namePart = proxyEnv.substring(0, atIdx)
    const colonIdx = namePart.indexOf(":")
    let name: string
    let authKey: string | undefined = undefined
    if (colonIdx >= 0) {
        name = namePart.substring(0, colonIdx)
        const key = namePart.substring(colonIdx + 1).trim()
        if (key.length > 0) {
            authKey = key
        }
    } else {
        name = namePart
    }

    const hostPortQuery = proxyEnv.substring(atIdx + 1)

    // Find colon for port, but there may be query before colon? No, colon is before port.
    const portColonIdx = hostPortQuery.indexOf(":")
    if (portColonIdx < 0) {
        return undefined
    }

    const host = hostPortQuery.substring(0, portColonIdx)
    const portAndQuery = hostPortQuery.substring(portColonIdx + 1)

    // Port may be followed by ? or # for query parameters
    let portStr = portAndQuery
    let queryStr = ""
    let queryIdx = -1
    for (let i = 0; i < portAndQuery.length; i++) {
        const ch = portAndQuery.charAt(i).toString()
        if (ch === '?' || ch === '#') {
            queryIdx = i
            break
        }
    }
    if (queryIdx >= 0) {
        portStr = portAndQuery.substring(0, queryIdx)
        queryStr = portAndQuery.substring(queryIdx)
    }

    const port = parseInt(portStr, 10)
    if (isNaN(port) || port <= 0 || port > 65535) {
        return undefined
    }

    // Parse query parameters for authentication key (overrides inline key)
    if (queryStr.length > 0) {
        const params = parseQueryParams(queryStr)
        // Check for key, auth, token parameters (server accepts key, auth, token)
        const queryKey = params.get("key") ?? params.get("auth") ?? params.get("token")
        if (queryKey !== undefined) {
            const trimmed = queryKey.trim()
            if (trimmed.length > 0) {
                authKey = trimmed
            }
        }
    }

    const result: GraspConfig = {
        name: name,
        host: host,
        port: port,
        authKey: authKey
    }
    return result
}

