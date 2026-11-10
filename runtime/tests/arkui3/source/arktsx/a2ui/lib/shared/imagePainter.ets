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
import { RunEffect, remember, rememberDisposable, rememberMutableState } from 'arkui.incremental.runtime'
import { ImagePainter, makeSkoalaImagePainter, makeSVGDataPainter } from "arktsx.ui"
import { Image as GrImage, Data } from "arktsx.graphics"

/** Detect SVG URLs by file extension. SVG images can't be decoded by the
 *  native raster decoder (makeFromEncodedData crashes on them), so callers
 *  should skip decoding and render a placeholder instead.
 *  Query params (e.g. icon.svg?color=...) are stripped before the check. */
// TODO: also strip URL fragments (#) before extension check.
// A URL like "not-svg.png#.svg" currently passes the SVG check — false positive
// (harmless: grey placeholder instead of crash), but "icon.svg#frag" also passes
// (correct). Fragments in image URLs are rare; fix if this code is reused outside
// the browser where URLs come from untrusted sources.
export function isSvgUrl(url: string): boolean {
    const queryIndex = url.indexOf("?")
    const urlNoQuery: string = queryIndex >= 0 ? url.substring(0, queryIndex) : url
    return urlNoQuery.length >= 4 && urlNoQuery.substring(urlNoQuery.length - 4).toLowerCase() === ".svg"
}

/** Marks the window between an effect being scheduled and the scope being disposed. */
class Liveness {
    live: boolean = true
}

/**
 * Decode image bytes into a painter with an *explicit* lifecycle.
 *
 * Decoding allocates a native image (GrImage: pixel buffers plus, for JPEG, the
 * codec's decode arrays). Native bytes are not charged to the ArkTS heap, so the
 * GC neither sees the pressure nor runs often enough to finalize the wrapper:
 * leaving the painter to the memo cache meant one decoded image retained per URL
 * ever shown — ~9k live image-sized blocks, 20 GB, on a signage client that
 * keeps streaming new slides.
 *
 * So the previous painter is closed as soon as its replacement exists (memo
 * re-run on a new URL), and the last one on unmount. `RasterPainter.close()`
 * releases the image; a painter only stops being painted when the node stops
 * showing it, at which point closing it under the renderer is safe.
 *
 * The effect runs off the manager's callback queue, so it can outlive the scope
 * that scheduled it (a node created and torn down in the same frame). Decoding
 * then would allocate a painter nothing is left to close, so a disposed scope
 * makes the callback a no-op — the decode never happens.
 */
@memo
function decodedPainter(data: Data, decode: (value: Data) => ImagePainter | undefined): ImagePainter | undefined {
    const state = rememberMutableState<ImagePainter | undefined>(undefined)
    const life = remember((): Liveness => new Liveness())
    RunEffect(data, (value: Data) => {
        if (!life.live) return
        const next = decode(value)
        const previous = state.value
        state.value = next
        if (previous !== undefined && previous !== next) {
            previous.close()
        }
    })
    rememberDisposable(() => undefined, () => {
        life.live = false
        state.value?.close()
    })
    return state.value
}

@memo
export function imagePainterFromData(data: Data): ImagePainter | undefined {
    return decodedPainter(data, (value: Data): ImagePainter | undefined => decodeRaster(value))
}

/** makeFromEncodedData (generated code) doesn't null-check the native return
 *  value — it crashes in Finalizable if decoding fails and returns nullptr.
 *  Guard with a size check and try-catch. */
function decodeRaster(data: Data): ImagePainter | undefined {
    if (data.size === 0) return undefined
    try {
        let image = GrImage.makeFromEncodedData(data)
        return makeSkoalaImagePainter(image)
    } catch (e) {
        console.error(`[imagePainterFromData] Failed to decode image data of size ${data.size}: ${e}`)
        return undefined
    }
}

@memo
export function imagePainterFromSVGData(data: Data): ImagePainter | undefined {
    return decodedPainter(data, (value: Data): ImagePainter | undefined => makeSVGDataPainter(value))
}