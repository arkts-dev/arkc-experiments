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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    rememberMutableState,
    RunEffect,
    rememberAnimator,
    constAnimation,
    periodicAnimation
} from "arkui.incremental.runtime"
import { a2uiIdProps, CatalogComponentCommonOptions, DynamicParser, DynamicString, UseA2UIStyle } from "./types"
import { currentDynamicValueResolver } from "./state"
import {
    AnimatedImageFromCodec,
    DataLoader,
    ImageCore as ArkImageCore,
    ImageFit,
    ImageStyle,
    ImageByPathSVG,
    CanvasCore,
    Color,
    ImagePainter,
    roundedCorners,
    Component,
    UseStyle,
    UseComponentInfo,
    OnDoubleClick,
    OnClick,
    OnPointerLongPress,
    ThemeStyle,
    Style,
    appendDefinedStyle,
    systemClipboard,
    CurrentWindowSize,
    Layer,
    LayerStyle,
    Alignment,
    SizePolicy
} from "arktsx.ui"
import {
    IconName
} from "./icon"
import {
    Codec,
    Data,
    PointerEvent,
    KeyboardModifiers,
    Canvas,
    Paint,
    PaintMode,
    RoundedRectangle
} from "arktsx.graphics"
import {
    getIconSvgPath
} from "./icon-svgs"
import { imagePainterFromData, imagePainterFromSVGData, isSvgUrl } from "./shared/imagePainter"

export enum ImageVariant {
    Icon,
    Avatar,
    SmallFeature,
    MediumFeature,
    LargeFeature,
    Header
}

/** Standalone enum parsing functions */
export function parseImageFit(value: string): ImageFit | undefined {
    switch (value.toLowerCase()) {
        case "contain": return ImageFit.Contain
        case "cover": return ImageFit.Cover
        case "fill": return ImageFit.Fill
        case "none": return ImageFit.None
        case "scale-down": return ImageFit.ScaleDown
        default: return undefined
    }
}

export function parseImageVariant(value: string): ImageVariant | undefined {
    switch (value.toLowerCase()) {
        case "icon": return ImageVariant.Icon
        case "avatar": return ImageVariant.Avatar
        case "smallfeature": return ImageVariant.SmallFeature
        case "mediumfeature": return ImageVariant.MediumFeature
        case "largefeature": return ImageVariant.LargeFeature
        case "header": return ImageVariant.Header
        default: return undefined
    }
}

export function parseFromImageVariant(value: ImageVariant): string {
    switch (value) {
        case ImageVariant.Icon: return "icon"
        case ImageVariant.Avatar: return "avatar"
        case ImageVariant.SmallFeature: return "smallFeature"
        case ImageVariant.MediumFeature: return "mediumFeature"
        case ImageVariant.LargeFeature: return "largeFeature"
        case ImageVariant.Header: return "header"
        default: return "mediumFeature"
    }
}

/**
 * Create ImageStyle with respect to image variant, fit mode, and
 * default image style based on current scope theme.
 *
 * @param variant - image size and style hint (icon, avatar, etc.)
 * @param fit - how the image should be resized to fit its container
 * @param style - additional styling
 * @returns image style
 */
@memo
function withImageStyle(
    variant: ImageVariant = ImageVariant.MediumFeature,
    fit: ImageFit = ImageFit.Contain,
    style: ImageStyle = {}
): ImageStyle {
    const result: ImageStyle = {}
    result.imageFit = fit
    // Apply scope theme for particular ImageVariant
    appendDefinedStyle(
        result,
        ThemeStyle("Image", parseFromImageVariant(variant))  // standard themed style for Image
    )
    // apply additional styling
    appendDefinedStyle(result, style)
    return result
}

export class ImageOptions extends CatalogComponentCommonOptions {
    /** Required: The URL of the image to display */
    url: DynamicString
    /** Optional: Specifies how the image should be resized to fit its container */
    fit?: ImageFit = ImageFit.Contain
    /** Optional: A hint for the image size and style */
    variant?: ImageVariant = ImageVariant.Icon
    /** Optional: Explicit width in pixels */
    width?: number = undefined
    /** Optional: Explicit height in pixels */
    height?: number = undefined

    constructor() {
        super()
        this.url = ""
    }
    constructor(id: string, url: DynamicString) {
        super(id)
        this.url = url
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): ImageOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Extract required url field - DynamicString
        const urlElem = jsonElement.tryGetElement("url")
        if (urlElem === undefined) {
            return undefined
        }
        const url = DynamicParser.parseDynamicString(urlElem)
        if (url === undefined) {
            return undefined
        }

        const options = new ImageOptions(commonOptions.id, url)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional fit field
        const fitElem = jsonElement.tryGetElement("fit")
        if (fitElem !== undefined && fitElem.jsonType === jsonx.JsonType.JsonString) {
            options.fit = parseImageFit(fitElem.asString())
        }

        // Parse optional variant field
        const variantElem = jsonElement.tryGetElement("variant")
        if (variantElem !== undefined && variantElem.jsonType === jsonx.JsonType.JsonString) {
            options.variant = parseImageVariant(variantElem.asString())
        }

        // Parse optional width field
        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined && widthElem.jsonType === jsonx.JsonType.JsonNumber) {
            options.width = widthElem.asDouble()
        }

        // Parse optional height field
        const heightElem = jsonElement.tryGetElement("height")
        if (heightElem !== undefined && heightElem.jsonType === jsonx.JsonType.JsonNumber) {
            options.height = heightElem.asDouble()
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

@memo
function extraImageStyle(width?: number, height?: number): ImageStyle {
    let s: ImageStyle = {}
    if (width !== undefined) {
        s.width = width
    }
    if (height !== undefined) {
        s.height = height
    }
    return s
}

@memo
function placeholderStyleForVariant(variant: ImageVariant, extraStyle: ImageStyle): Style {
    let s: Style = {
        color: Color.rgb(230, 230, 230),
        clippable: true,
    }
    switch (variant) {
        case ImageVariant.Icon:
            s.width = 24
            s.height = 24
            s.widthPolicy = SizePolicy.Fixed
            s.heightPolicy = SizePolicy.Fixed
            s.corners = roundedCorners(4)
            break
        case ImageVariant.Avatar:
            s.width = 40
            s.height = 40
            s.widthPolicy = SizePolicy.Fixed
            s.heightPolicy = SizePolicy.Fixed
            s.corners = roundedCorners(15)
            break
        case ImageVariant.SmallFeature:
            s.width = 120
            s.minHeight = 120
            s.widthPolicy = SizePolicy.Fixed
            s.heightPolicy = SizePolicy.Wrapped
            s.corners = roundedCorners(8)
            break
        case ImageVariant.MediumFeature:
            s.minWidth = 320
            s.maxWidth = 440
            s.minHeight = 200
            s.widthPolicy = SizePolicy.Stretched
            s.heightPolicy = SizePolicy.Wrapped
            s.corners = roundedCorners(8)
            break
        case ImageVariant.LargeFeature:
            // The placeholder reserves the space the real image will occupy, so it has
            // to match that style (A2UIImage's largeFeature): Stretched, no absolute
            // minimum. The pair here was doubly wrong — a 500 minimum cannot be
            // satisfied inside a 344-wide content area, and it exceeded its own 440
            // maximum.
            s.maxWidth = 600
            s.minHeight = 200
            s.widthPolicy = SizePolicy.Stretched
            s.heightPolicy = SizePolicy.Wrapped
            s.corners = roundedCorners(8)
            break
        case ImageVariant.Header:
            s.height = 200
            s.widthPolicy = SizePolicy.Stretched
            s.heightPolicy = SizePolicy.Fixed
            break
    }
    if (extraStyle.width !== undefined) {
        s.width = extraStyle.width
        s.widthPolicy = SizePolicy.Fixed
    }
    if (extraStyle.height !== undefined) {
        s.height = extraStyle.height
        s.heightPolicy = SizePolicy.Fixed
    }
    return s
}

/**
 * Kill switch for animated images on the client.
 *
 * Playing them froze the device: the app's main thread stopped responding for
 * six seconds in the ArkTS runtime (THREAD_BLOCK_6S in libarkruntime) while a
 * server-served APNG placeholder was on screen. Off for now — a placeholder is
 * a still frame again, which is what it was before, and no image load pays for
 * a codec it will not use. Turn this back on to resurrect the animated path.
 */
const PLAY_ANIMATED_IMAGES = false

/**
 * The codec for `data` when it holds an animation, else undefined.
 *
 * `Codec.makeFromData` reads the container's metadata and nothing else — the
 * frames are decoded later, one at a time — so asking "is this animated?" costs
 * a header parse and leaves the still-image path exactly as it was.
 *
 * SVG is drawn from its own source rather than decoded, so it has no codec to
 * consult.
 */
function animatedCodec(url: string, data: Data): Codec | undefined {
    // Returning before `Codec.makeFromData` is the point of the switch: every
    // image load — still ones included — would otherwise pay for a header parse
    // it has no use for.
    if (!PLAY_ANIMATED_IMAGES) return undefined
    if (isSvgUrl(url)) return undefined
    try {
        const codec = Codec.makeFromData(data)
        // 0 is what a decoder reports for "no frame table"; one frame is a still.
        // A still has no use for the codec, and leaving it to the GC would hide a
        // decoded container behind a finalizer that native bytes never trigger.
        if (codec.framesInfo.length <= 1) {
            codec.close()
            return undefined
        }
        return codec
    } catch (e) {
        console.error(`[A2UIImage] could not read frame table: ${e}`)
        return undefined
    }
}

@memo
function brokenImagePlaceholder(variant: ImageVariant, extraStyle: ImageStyle, url: string): void {
    let placeholderStyle = placeholderStyleForVariant(variant, extraStyle)
    CanvasCore(placeholderStyle, (canvas: Canvas, rect: RoundedRectangle): void => {
        const cx: float = ((rect.left + rect.right) / 2).toFloat()
        const cy: float = ((rect.top + rect.bottom) / 2).toFloat()
        const r: float = (Math.min(rect.width, rect.height) * 0.15).toFloat()
        const strokePaint = Paint.make()
        strokePaint.setMode(PaintMode.STROKE)
        strokePaint.setStrokeWidth(Math.max(2.0, r * 0.15).toFloat())
        strokePaint.setColor(Color.rgb(200, 80, 80).value)
        // X mark
        canvas.drawLine((cx - r).toFloat(), (cy - r).toFloat(), (cx + r).toFloat(), (cy + r).toFloat(), strokePaint)
        canvas.drawLine((cx + r).toFloat(), (cy - r).toFloat(), (cx - r).toFloat(), (cy + r).toFloat(), strokePaint)
    })
}

@memo
export function A2UIImage(options: ImageOptions): void {
    let resolver = currentDynamicValueResolver()
    let url: string = resolver.resolveDynamicString(options.url) ?? ""
    if (options.variant === undefined) {
        options.variant = ImageVariant.Icon
    }
    let variant = options.variant!
    let hasError = url.startsWith("error://")
    // Set when the retries are spent: the picture is not coming. The checks below
    // then show the broken-image state instead of leaving the grey loading
    // placeholder up forever, which reads as "still working".
    let loadFailed = rememberMutableState<boolean>(false)
    UseComponentInfo({name: "A2UIImage", hint: url, properties: a2uiIdProps(options.id)})
    let extraStyle = extraImageStyle(options.width, options.height)
    if (hasError) {
        // Show broken image placeholder instead of spinner
        brokenImagePlaceholder(variant, extraStyle, url)
        return
    }
    if (loadFailed.value) {
        // The load failed outright — a transport error, or a URL the server no
        // longer serves. Show that, rather than a loading placeholder that never
        // resolves.
        brokenImagePlaceholder(variant, extraStyle, url)
        return
    }
    // Use RunEffect + rememberMutableState pattern (same as imagePainterState)
    let imageData = rememberMutableState<Data | undefined>(undefined)
    // Set when the bytes turn out to be an animation, in the same step that sets
    // imageData: the two describe the same payload, and the render below picks
    // its branch from whichever is current.
    let codec = rememberMutableState<Codec | undefined>(undefined)
    let overlayShown = rememberMutableState<boolean>(false)
    // Spinner animator: initial parameter=true means spinner active immediately.
    // Parameter is set to false only in async callbacks (reactions to network events),
    // never during render — avoids "prohibited to modify state" crash.
    const animator = rememberAnimator<boolean, number>(true, (loading: boolean) =>
        loading
            ? periodicAnimation<number>(16, (count: long): number => count.toFloat())
            : constAnimation<number>(0))
    // Only attempt loading when URL is non-empty.
    // Streaming may send Image with url="" while image is being generated
    // asynchronously — skip DataLoader.load("") to avoid error spam.
    if (url.length > 0) {
        // One fetch per URL, no polling: the server owns the artifact's state
        // machine and re-delivers the component (under a fresh id) when the bytes
        // are there — that delivery is what changes `url` and lands here.
        RunEffect(url, (url: string) => {
            animator.parameter = true // restart spinner for new URL
            loadFailed.value = false
            DataLoader.load(url).then((data: Data): void => {
                imageData.value = data
                codec.value = animatedCodec(url, data)
                animator.parameter = false // stop spinner — async event, safe to write state
            }).catch((err: Error): void => {
                console.error(`[A2UIImage] load failed for ${url}: ${err}`)
                animator.parameter = false
                loadFailed.value = true
            })
        })
    }
    let data = imageData.value
    let painter: ImagePainter | undefined = undefined
    if (data !== undefined) {
        if (isSvgUrl(url)) {
            painter = imagePainterFromSVGData(data)
        } else {
            painter = imagePainterFromData(data)
        }
    }
    if (codec.value !== undefined) {
        // The payload is an animation. The server serves its loading placeholder
        // as an APNG, so a picture that is still being made shimmers instead of
        // sitting there as a single grey frame — the progress is visible without
        // the client polling for it.
        AnimatedImageFromCodec(codec.value!,
            withImageStyle(
                variant,
                options.fit,
                extraStyle
            )
        ) {
            UseA2UIStyle(options)
            OnDoubleClick((_event: PointerEvent): void => {
                if (imageData.value !== undefined) {
                    try {
                        systemClipboard().setImageData(imageData.value!)
                        console.log("[A2UIImage] Image copied to clipboard via double-click")
                    } catch (e) {
                        console.error(`[A2UIImage] Failed to copy image to clipboard: ${e}`)
                    }
                }
            })
            OnClick((event: PointerEvent): void => {
                if (event.modifiers.has(KeyboardModifiers.Control)) {
                    console.log(`[A2UIImage] ctrl-click on id=${options.id}`)
                    overlayShown.value = true
                }
            })
            OnPointerLongPress((_event: PointerEvent): void => {
                console.log(`[A2UIImage] long press on id=${options.id}`)
                overlayShown.value = true
            })
        }
    } else if (painter !== undefined) {
        // @SuppressWarnings("redundant-non-null-assertion")
        const resolvedData: Data = data!  // safe: painter only assigned when data !== undefined
        ArkImageCore(painter,
            withImageStyle(
                variant,
                options.fit,
                extraStyle
            )
        ) {
            UseA2UIStyle(options)
            OnDoubleClick((_event: PointerEvent): void => {
                if (imageData.value !== undefined) {
                    try {
                        systemClipboard().setImageData(imageData.value!)
                        console.log("[A2UIImage] Image copied to clipboard via double-click")
                    } catch (e) {
                        console.error(`[A2UIImage] Failed to copy image to clipboard: ${e}`)
                    }
                }
            })
            OnClick((event: PointerEvent): void => {
                if (event.modifiers.has(KeyboardModifiers.Control)) {
                    console.log(`[A2UIImage] ctrl-click on id=${options.id}`)
                    overlayShown.value = true
                }
            })
            OnPointerLongPress((_event: PointerEvent): void => {
                console.log(`[A2UIImage] long press on id=${options.id}`)
                overlayShown.value = true
            })
        }
        if (overlayShown.value) {
            ImageOverlay(painter, (): void => { overlayShown.value = false })
        }
    } else {
        // Show animated placeholder with rotating spinner.
        // Animation is stopped via animator.parameter=false when image loads.
        let placeholderStyle = placeholderStyleForVariant(variant, extraStyle)
        CanvasCore(placeholderStyle, (canvas: Canvas, rect: RoundedRectangle): void => {
            const cx = ((rect.left + rect.right) / 2).toFloat()
            const cy = ((rect.top + rect.bottom) / 2).toFloat()
            const r: float = (Math.min(rect.width, rect.height) * 0.15).toFloat()
            const paint = Paint.make()
            paint.setMode(PaintMode.STROKE)
            paint.setStrokeWidth(Math.max(2.0, r * 0.25).toFloat())
            paint.setColor(Color.rgb(180, 180, 180).value)
            canvas.save()
            canvas.rotatePivot(animator.value.toFloat(), cx, cy)
            canvas.drawArc(
                cx - r, cy - r, cx + r, cy + r,
                0.0.toFloat(), 270.0.toFloat(), false, paint
            )
            canvas.restore()
        })
    }
}

@memo
function ImageOverlay(painter: ImagePainter, onClose: () => void): void {
    let screenSize = CurrentWindowSize()
    Layer({ modal: true } as LayerStyle) {
        OnClick((_event: PointerEvent): void => {
            onClose()
        })
        ArkImageCore(painter, { imageFit: ImageFit.Contain }) {
            UseStyle({
                width: screenSize.width,
                height: screenSize.height,
            })
        }
    }
}
