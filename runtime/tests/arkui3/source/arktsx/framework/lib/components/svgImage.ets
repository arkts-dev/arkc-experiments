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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    rememberMutableState,
    RunEffect,
} from 'arkui.incremental.runtime'
import { Data } from 'arktsx.graphics'
import { DirectBuffer } from 'arktsx.io'
import { OutI32 } from 'arktsx.utils'
import { ImageStyle, ImageAttach } from './image'
import { ImagePainter, makeSVGDataPainter } from '../graphics/imagePainter'
import { DataLoader } from '../utils/loader'
import { AmbientThemeState } from '../theme/theme'
import { Colors } from '../theme/colors'
import { substituteSvgRoleColors } from '../theme/svgRoleColors'

/**
 * Adds a node to the composition that renders an SVG image from raw string content.
 *
 * Re-parses the SVG only when svgContent changes (@memo guards against
 * same-reference re-evaluation). Callers that produce fresh strings with the
 * same content should cache at the call site.
 */
@memo
export function SVGImage(
    svgContent: string,
    style?: ImageStyle,
    @memo
    content?: () => void
): void {
    const resolved = substituteSvgRoleColors(svgContent, AmbientThemeState()?.value?.colors)
    const data = Data.makeFromString(resolved)
    const painter = makeSVGDataPainter(data)
    SVGImageAttach(painter, style, content, svgContent.substring(0, 40))
}

/**
 * Adds a node to the composition that renders an SVG image from a Data object.
 */
@memo
export function SVGImageFromData(
    data: Data,
    style?: ImageStyle,
    @memo
    content?: () => void
): void {
    const painter = makeSVGDataPainter(data)
    SVGImageAttach(painter, style, content, "data")
}

/**
 * Adds a node to the composition that renders an SVG image loaded from a URL.
 * Loads the SVG data asynchronously and renders a placeholder while loading.
 *
 * Uses a generation counter to discard stale responses when the URL changes
 * before a prior load completes.
 */
@memo
export function SVGImageFromUrl(
    url: string,
    style?: ImageStyle,
    @memo
    content?: () => void
): void {
    const painterState = rememberMutableState<ImagePainter | undefined>(undefined)
    const generation = rememberMutableState<number>(0)
    // Read the theme once, in the render body, so the async loader — which runs
    // outside the memo context — has the colours to substitute the role
    // vocabulary with when the drawing lands.
    const colors = AmbientThemeState()?.value?.colors
    RunEffect(url, (url: string) => {
        const gen = ++generation.value
        DataLoader.load(url).then((data: Data) => {
            if (gen === generation.value) {
                painterState.value = svgPainterFromData(data, colors)
            }
        }).catch((err: Error) => {
            if (gen === generation.value) {
                // Strip query params to avoid leaking access tokens in logs.
                const safeUrl = url.indexOf('?') >= 0 ? url.substring(0, url.indexOf('?')) : url
                console.error(`[SVGImage] Failed to load SVG from ${safeUrl}: ${err}`)
                painterState.value = undefined
            }
        })
    })
    SVGImageAttach(painterState.value, style, content, url)
}

// Resolves the `var(--role)` vocabulary on the bytes a url returned and builds
// the static painter. Paints the bytes directly when there is nothing to
// substitute (no theme, or no `var(--` token) rather than re-encoding a copy.
function svgPainterFromData(data: Data, colors: Colors | undefined): ImagePainter | undefined {
    if (colors === undefined || data.size <= 0) {
        return makeSVGDataPainter(data)
    }
    const svg = decodeSvgString(data)
    if (svg.indexOf('var(--') < 0) {
        return makeSVGDataPainter(data)
    }
    return makeSVGDataPainter(Data.makeFromString(substituteSvgRoleColors(svg, colors)))
}

// Decode the bytes a url returned, with the `var(--role)` vocabulary resolved
// against [colors] — the shared half of the static and animated from-url paths.
export function resolvedSvgString(data: Data, colors: Colors | undefined): string {
    if (data.size <= 0) return ''
    return substituteSvgRoleColors(decodeSvgString(data), colors)
}

// Decode the raw bytes. No owner is passed to DirectBuffer: the Data is a live
// parameter consumed synchronously, so the wrapper must not outlive (or free) it.
function decodeSvgString(data: Data): string {
    const buffer = new DirectBuffer(data.writableData(), data.size)
    const usedBytes = new OutI32()
    return buffer.decodeToString(0, data.size, usedBytes)
}

/**
 * Attaches an SVG image node. Delegates to ImageAttach from image.ets
 * which shares the same ImageCoreNode layout/paint infrastructure.
 */
@memo
function SVGImageAttach(
    painter: ImagePainter | undefined,
    style: ImageStyle | undefined,
    @memo
    content: (() => void) | undefined,
    hint: string,
) {
    ImageAttach(painter, style, content, { name: "SVGImage", hint: hint }, "Image")
}
