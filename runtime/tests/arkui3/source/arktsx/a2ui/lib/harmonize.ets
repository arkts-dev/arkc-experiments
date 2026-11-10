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

/*
Harmonization: pulling a photo's own hue into the page's scheme.

The recipe (see smarty/m3-image-treatments/card-harmonization.md):

    imageHue   = dominant hue of the photo
    harmonized = rotate imageHue toward the scheme's PRIMARY hue, clamped ±15°
    fill       = resolve(harmonized, tertiaryChroma, containerTone)

Hue and tone are orthogonal: the rotation moves the hue toward the scheme so the
card *belongs*, the tone ladder carries the contrast, and the clamp (±15°) is what
keeps the photo's identity from being erased. The rotation and the resolution are
the theme code already in `arktsx/framework/lib/theme/palette.ets`; the only new
lines here are the clamped rotation and the dominant-hue extraction.

The extraction is client-side by necessity: the daemon has no image decoder (the
search op is Node-import-free and sees only bytes), while this side has the
framework's Codec/Bitmap pipeline. It runs once per picture, off the render loop,
and a greyscale picture (no hue) falls back to the kind's own gradient.
*/

import {
    CielabColorModel,
    Color,
    DataLoader,
    colorToChroma,
    colorToHsl,
    colorToTone,
} from "arktsx.ui"
import { Bitmap, Codec } from "arktsx.graphics"

/** How wide the sampling grid is, on the longest side: ~24×24 = ~576 reads. */
const SAMPLE_GRID: double = 24.0
/** Pixels whose RGB spread is below this are grey and carry no hue to vote with. */
const GREY_CHROMA: double = 8.0
/** M3's `harmonize` clamp: the rotation toward the scheme hue is capped at ±15°. */
const HARMONIZE_CLAMP: double = 15.0

/** Rotate `imageHue` toward `primaryHue` along the shortest path, clamped to ±15°. */
export function harmonizeHue(imageHue: double, primaryHue: double): double {
    let delta = primaryHue - imageHue
    while (delta > 180.0) delta -= 360.0
    while (delta <= -180.0) delta += 360.0
    const clamped = Math.max(-HARMONIZE_CLAMP, Math.min(HARMONIZE_CLAMP, delta))
    let result = imageHue + clamped
    if (result < 0.0) result += 360.0
    if (result >= 360.0) result -= 360.0
    return result
}

/**
 * The saturation-weighted dominant hue of a picture, decoded from its bytes.
 *
 * Hue is circular, so it is accumulated as a vector (cos/sin weighted by RGB
 * chroma) and reduced with atan2 — a photo half red (355°) and half orange (5°)
 * averages to 0°, not 180°. Chroma is the RGB spread, so a grey pixel votes with
 * zero weight and near-grey noise is dropped below [GREY_CHROMA].
 */
export async function dominantHueFromUrl(url: string): Promise<double> {
    const data = await DataLoader.load(url)
    const codec = Codec.makeFromData(data)
    const info = codec.imageInfo
    const bitmap = Bitmap.make()
    // Decode into a plain N32 bitmap, not the codec's own image info. A real
    // photo (JPEG with an embedded ICC profile) carries a colour-space whose
    // pointer `allocPixelsRowBytes` reconstructs with signed 32-bit
    // sign-extension — a native-binding bug that crashes on exactly this input.
    // Hue extraction does not need colour management (a ±15° rotation does not
    // care which space the pixels came from), so the N32 target is both safe and
    // cheaper.
    if (!bitmap.allocN32Pixels(info.width, info.height, false)) {
        throw new Error(`dominantHueFromUrl: cannot allocate ${info.width}x${info.height} bitmap`)
    }
    codec.readPixels(bitmap, 0, -1)
    const pixels = bitmap.peekPixels()
    if (pixels === undefined) {
        throw new Error("dominantHueFromUrl: cannot peek decoded pixels")
    }

    const maxDim = info.width >= info.height ? info.width : info.height
    let stride = Math.floor(maxDim.toDouble() / SAMPLE_GRID).toInt()
    if (stride < 1) stride = 1

    let sumSin = 0.0
    let sumCos = 0.0
    let sumWeight = 0.0
    for (let y = 0; y < info.height; y += stride) {
        for (let x = 0; x < info.width; x += stride) {
            const packed = pixels.getColor(x, y)
            const red = (packed >>> 16) & 0xFF
            const green = (packed >>> 8) & 0xFF
            const blue = packed & 0xFF
            const max = Math.max(red, Math.max(green, blue))
            const min = Math.min(red, Math.min(green, blue))
            const chroma = max - min
            if (chroma < GREY_CHROMA) continue
            const hue = colorToHsl(Color.rgb(red, green, blue)).hue
            const radians = hue * Math.PI / 180.0
            sumSin += Math.sin(radians) * chroma
            sumCos += Math.cos(radians) * chroma
            sumWeight += chroma
        }
    }
    if (sumWeight <= 0.0) {
        throw new Error("dominantHueFromUrl: picture is greyscale, no hue to harmonize")
    }
    let hue = Math.atan2(sumSin, sumCos) * 180.0 / Math.PI
    if (hue < 0.0) hue += 360.0
    return hue
}

/**
 * The card's harmonized accent fill: the photo's dominant hue rotated toward the
 * scheme primary and resolved at the tertiary container's tone and chroma.
 *
 * `resolve(hue, chroma, tone)` reuses `CielabColorModel` from the theme, so the
 * contrast is exactly the tertiary container's — the rotation moves only hue.
 */
export function harmonizeFill(
    imageHue: double,
    primary: Color,
    tertiaryContainer: Color,
): Color {
    const hue = harmonizeHue(imageHue, colorToHsl(primary).hue)
    const chroma = colorToChroma(tertiaryContainer)
    const tone = colorToTone(tertiaryContainer)
    return new CielabColorModel().resolve(hue, chroma, tone)
}
