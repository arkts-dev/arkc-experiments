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
import { modulo } from '../utils'
import {
    Bitmap,
    BlendMode,
    Canvas,
    ClipMode,
    Codec,
    ColorFilter,
    Data,
    ImageFilter,
    IRect,
    Paint,
    RecorderType,
    Rectangle,
    SamplingMode,
    samplingModeDefault,
    Path
} from 'arktsx.graphics'
import {
    frameAnimation,
    NodeAttach,
    remember,
    rememberAnimatedState,
    rememberMutableState,
    Repeat,
    RunEffect,
} from 'arkui.incremental.runtime'
import { Shadow, ShadowType } from '../graphics/shadow'
import { ComponentNode, ComponentInfo, UseLayout, UseStyle, UseComponentInfo } from './component'
import { svgIconName } from './icons'
import { Alignment, HorizontalAlignment, Layouts, Position, Size, SizePolicy, VerticalAlignment, absoluteAlignment, horizontalAlignment, verticalAlignment } from '../layout'
import { ThemeStyle } from '../theme/theme'
import { ImagePainter, ImagePainterType, imagePainterState } from '../graphics/imagePainter'
import {
    pathPainterSVG,
    pathPainter,
    IconColorLayer,
    pathPainterSVGMulti
} from '../graphics/pathPainter'
import { Style } from './style'
import { ComponentType } from './types'
import { DataLoader } from '../utils/loader'
import { BitmapPainter } from '../graphics/bitmapPainter'
import { ComponentDrawer, DrawOperator, } from '../render'

// Temporary definitions for missing sampling mode constants
const samplingModeCatmullRom: SamplingMode = samplingModeDefault
const samplingModeLinear: SamplingMode = samplingModeDefault
const samplingModeMitchell: SamplingMode = samplingModeDefault

function identityFilter(): ImageFilter {
    return ImageFilter.makeArithmetic(0.0f, 0.0f, 0.0f, 0.0f, false, undefined, undefined, IRect.empty())
}

export class ImageDrawer extends ComponentDrawer {
    imageAlignment: Alignment = Alignment.Center
    imageFit: ImageFit = ImageFit.Contain
    imageRepeat: ImageRepeat = ImageRepeat.None
    imageRtl: boolean = false
    imageSampling: ImageSampling = ImageSampling.Linear
    imageScaleFactor: number = 1
    imageShadow?: Shadow
    tileShiftX: number = 0
    tileShiftY: number = 0
    imageSize?: Size
    imageOffset?: Position
    overlay: boolean = false
    painter?: ImagePainter

    get samplingMode(): SamplingMode {
        // @SuppressWarnings("non-exhaustive-switch")
        switch (this.imageSampling) {
            case ImageSampling.Linear: return samplingModeLinear
            case ImageSampling.Mitchell: return samplingModeMitchell
            case ImageSampling.CatmullRom: return samplingModeCatmullRom
        }
        return samplingModeDefault
    }

    drawComponent(canvas: Canvas, node: ComponentNode): void {
        try {
            this.scope?.enter()
            if (node.style.color.alpha != 0 && node.style.shadow?.type != ShadowType.Inner) {
                DrawOperator.shadow(canvas, this, node.style.shadow)
            }
            DrawOperator.shape(canvas, this, node.style.color, node.style.gradient)
            // @SuppressWarnings("implicit-truthiness")
            if (this.painter) {
                const rect = this.rect!
                if (node.style.clippable) {
                    canvas.save()
                    canvas.clipRRect(rect, ClipMode.INTERSECT, true)
                }
                const padding = node.style.padding
                this.paint(canvas, this.painter!, node, rect.toRect().innerRect(padding.start.toFloat(), padding.top.toFloat(), padding.end.toFloat(), padding.bottom.toFloat()))
                if (node.style.clippable) {
                    canvas.restore()
                }
            }
            if (node.style.shadow?.type == ShadowType.Inner) {
                DrawOperator.shadow(canvas, this, node.style.shadow)
            }
            DrawOperator.stroke(canvas, this, node.style.stroke)
        } finally {
            this.scope?.leave()
        }
    }

    // ImageCore cannot draw shadow based on light point and we need to
    // define coefficients for correction between shadow based on
    // light points and shadows based on blur.
    private defaultLightElevationOffset = 0.04
    private defaultLightElevationRadius = 0.3
    private _paint = Paint.make()
    private _shadow?: Shadow
    private _overlayColor?: number

    protected paint(canvas: Canvas, painter: ImagePainter, node: ComponentNode, rect: Rectangle): void {
        const painterWidth = this.imageScaleFactor * (this.imageSize?.width ?? painter.width)
        const painterHeight = this.imageScaleFactor * (this.imageSize?.height ?? painter.height)
        if (painterWidth <= 0 || painterHeight <= 0) return // nothing to paint

        let x: float = rect.left + (this.imageOffset?.x ?? 0).toFloat()
        let y: float = rect.top + (this.imageOffset?.y ?? 0).toFloat()
        let width: float = rect.right - rect.left
        let height: float = rect.bottom - rect.top
        if (width <= 0 || height <= 0) return // nowhere to paint

        switch (this.imageFit) {
            case ImageFit.Fill:
                break
            case ImageFit.None:
                width = painterWidth.toFloat()
                height = painterHeight.toFloat()
                break
            case ImageFit.ScaleDown:
                if (painterWidth <= width && painterHeight <= height) {
                    width = painterWidth.toFloat()
                    height = painterHeight.toFloat()
                    break
                } else {
                    // Apply contain logic
                    const min = painterWidth / painterHeight * height
                    if (min < width) {
                        width = Math.ceil(min).toFloat()
                    }
                    else if (min > width) {
                        height = Math.ceil(painterHeight / painterWidth * width).toFloat()
                    }
                    break
                }
            case ImageFit.Contain:
                const min = painterWidth / painterHeight * height
                if (min < width) {
                    width = Math.ceil(min).toFloat()
                }
                else if (min > width) {
                    height = Math.ceil(painterHeight / painterWidth * width).toFloat()
                }
                break
            case ImageFit.Cover:
                const max = painterWidth / painterHeight * height
                if (max > width) {
                    width = max.toFloat()
                }
                else if (max < width) {
                    height = (painterHeight / painterWidth * width).toFloat()
                }
                break
        }
        if (width < 1 || height < 1) return // scaled image too small

        const alignment = absoluteAlignment(this.imageAlignment, this.imageRtl)
        if (horizontalAlignment(alignment) === HorizontalAlignment.Center) {
            x += (rect.width - width) / 2
        }
        else if (horizontalAlignment(alignment) === HorizontalAlignment.Right) {
            x += (rect.width - width)
        }
        if (verticalAlignment(alignment) === VerticalAlignment.Center) {
            y += (rect.height - height) / 2
        }
        else if (verticalAlignment(alignment) === VerticalAlignment.Bottom) {
            y += (rect.height - height)
        }


        this._paint.color = node.style.foreground?.value ?? 0
        this._paint.isAntiAlias = true

        const imageShadow = this.imageShadow
        if (imageShadow) {
            let createShadow = false
            if (this._shadow == null || !this._shadow!.equals(imageShadow)) {
                this._shadow = imageShadow
                createShadow = true
            }
            if (createShadow) {
                const shadow = imageShadow
                let x = 0.0f
                let y = (shadow.elevation * this.defaultLightElevationOffset).toFloat()
                let radius = (shadow.elevation * this.defaultLightElevationRadius).toFloat()
                // @SuppressWarnings("non-exhaustive-switch")
                switch (shadow.type) {
                    case ShadowType.Blur:
                    case ShadowType.Inner: {
                        x = shadow.offset.x
                        y = shadow.offset.y
                        radius = shadow.radius.toFloat()
                        break
                    }
                }
                this._paint.imageFilter = ImageFilter.makeDropShadow(
                    x.toFloat(),
                    y.toFloat(),
                    radius.toFloat(),
                    radius.toFloat(),
                    shadow.color.value.toInt(),
                    identityFilter(),
                    IRect.empty()
                )
            }
        }

        if (this.painter?.type !== ImagePainterType.SVG) {
            if (this.overlay && (node.style.foreground?.value ?? 0) !== 0) {
                let createOverlay = false
                if (this._overlayColor !== (node.style.foreground?.value ?? 0)) {
                    this._overlayColor = node.style.foreground?.value ?? 0
                    createOverlay = true
                }
                if (createOverlay && this._overlayColor !== undefined) {
                    this._paint.colorFilter = ColorFilter.makeBlend(this._overlayColor!.toInt(), BlendMode.SRC_ATOP)
                }
            }
        }

        switch (this.imageRepeat) {
            case ImageRepeat.Both:
                x += this.tileShiftX.toFloat() * width
                while (x > rect.left) x -= width
                y += this.tileShiftY.toFloat() * height
                while (y > rect.top) y -= height
                painter.paintTiled(canvas, Rectangle.makeXYWH(x, y, width, height), rect, this._paint, this.samplingMode)
                break
            case ImageRepeat.Horizontal:
                x += this.tileShiftX.toFloat() * width
                while (x > rect.left) x -= width
                painter.paintTiled(canvas, Rectangle.makeXYWH(x, y, width, height), new Rectangle(rect.left, y, rect.right, y + height), this._paint, this.samplingMode)
                break
            case ImageRepeat.Vertical:
                y += this.tileShiftY.toFloat() * height
                while (y > rect.top) y -= height
                painter.paintTiled(canvas, Rectangle.makeXYWH(x, y, width, height), new Rectangle(x, rect.top, x + width, rect.bottom), this._paint, this.samplingMode)
                break
            case ImageRepeat.None:
                painter.paint(canvas, Rectangle.makeXYWH(x, y, width, height), this._paint, this.samplingMode, this.imageFit == ImageFit.Fill)
                break
        }
    }

    private _cachedOverlayPaint?: Paint
    makePainter(node: ComponentNode): Paint | undefined {
        if (this.painter?.type === ImagePainterType.SVG) {
            if (this.overlay && (node.style.foreground?.value ?? 0) !== 0) {
                let createOverlay = false
                if (this._cachedOverlayPaint) {
                    if (this._overlayColor !== (node.style.foreground?.value ?? 0)) {
                        this._overlayColor = node.style.foreground?.value ?? 0
                        this._cachedOverlayPaint!.reset()
                        createOverlay = true
                    }
                } else {
                    this._cachedOverlayPaint = Paint.make()
                    this._overlayColor = node.style.foreground?.value ?? 0
                    createOverlay = true
                }
                if (createOverlay) {
                    this._cachedOverlayPaint!.colorFilter = ColorFilter.makeBlend(this._overlayColor!.toInt(), BlendMode.SRC_ATOP)
                }
                return this._cachedOverlayPaint
            }
        }
        return undefined
    }
}

/**
 * Specifies how the image should fit the display area.
 */
export enum ImageFit {
    /**
     * The image changes its size to fit the display area.
     * Note that its aspect ratio is not retained in this case.
     */
    Fill,
    /**
     * The image does not scale to fit the display boundaries.
     */
    None,
    /**
     * The image is scaled with its aspect ratio retained for both sizes to be less than or equal to the display boundaries
     * only if the width and height of the image are greater than the display boundaries.
     */
    ScaleDown,
    /**
     * The image is scaled with its aspect ratio retained for both sizes to be less than or equal to the display boundaries.
     * In this case, at least one of the sizes will be equal to the corresponding size of the display area.
     */
    Contain,
    /**
     * The image is scaled with its aspect ratio retained for both sizes to be greater than or equal to the display boundaries.
     * In this case, at least one of the sizes will be equal to the corresponding size of the display area.
     */
    Cover,
}

/**
 * Specifies how the image should repeat itself within the display area.
 */
export enum ImageRepeat {
    /**
     * The image is not repeatedly drawn.
     */
    None,
    /**
     * The image is repeatedly drawn only along the vertical axis.
     */
    Vertical,
    /**
     * The image is repeatedly drawn only along the horizontal axis.
     */
    Horizontal,
    /**
     * The image is repeatedly drawn along both axes.
     */
    Both,
}

/**
 * Specifies the mode of image sampling
 */
export enum ImageSampling {
    /**
     * The simplest possible interpolation algorithm.
     * It selects the value of the nearest pixel.
     */
    Nearest,
    /**
     * A slightly more sophisticated interpolation method.
     * It interpolates from the nearest four mapped source pixels.
     */
    Linear,
    /**
     * Interpolation by Mitchell-Netravali cubic filter.
     */
    Mitchell,
    /**
     * Interpolation by Catmull-Rom spline.
     */
    CatmullRom,
}


export interface ImageOptions {
    // @SuppressWarnings("optional-interface-property")
    imageAlignment?: Alignment
    // @SuppressWarnings("optional-interface-property")
    imageFit?: ImageFit
    // @SuppressWarnings("optional-interface-property")
    imageRepeat?: ImageRepeat
    // @SuppressWarnings("optional-interface-property")
    imageRtl?: boolean
    // @SuppressWarnings("optional-interface-property")
    imageSampling?: ImageSampling
    // @SuppressWarnings("optional-interface-property")
    imageScaleFactor?: number
    // @SuppressWarnings("optional-interface-property")
    imageShadow?: Shadow
    // @SuppressWarnings("optional-interface-property")
    tileShiftX?: number
    // @SuppressWarnings("optional-interface-property")
    tileShiftY?: number
    // @SuppressWarnings("optional-interface-property")
    imageSize?: Size
    // @SuppressWarnings("optional-interface-property")
    imageOffset?: Position
    // @SuppressWarnings("optional-interface-property")
    overlay?: boolean
}

export literal class ImageStyle extends Style implements ImageOptions {
    imageAlignment?: Alignment
    imageFit?: ImageFit
    imageRepeat?: ImageRepeat
    imageRtl?: boolean
    imageSampling?: ImageSampling
    imageScaleFactor?: number
    imageShadow?: Shadow
    tileShiftX?: number
    tileShiftY?: number
    imageSize?: Size
    imageOffset?: Position
    overlay?: boolean
    /**
     * This option is for backward compatibility and it makes sense only if `imageFit` is not specified.
     * You can specify `keepAspectRatio: false` to fill the whole display area with the image.
     * @see ImageFit.Fill
     */
    keepAspectRatio?: boolean

    /**
     * This option is for backward compatibility and it makes sense only if `imageRepeat` is not specified.
     * You can specify `tiling: true` to draw the image repeatedly within the whole display area.
     * @see ImageRepeat.Both
     */
    tiling?: boolean
}

/**
 * @internal
 */
export class ImageCoreNode extends ComponentNode {
    private geometryCheck = false

    get imageScaleFactor(): number {
        return this.drawer.imageScaleFactor
    }

    get keepAspectRatio(): boolean {
        return this.drawer.imageFit != ImageFit.Fill
    }

    /** True when the fit guarantees the whole image is drawn inside the node box (no crop). */
    get containsWholeImage(): boolean {
        const fit = this.drawer.imageFit
        return fit != ImageFit.Cover && fit != ImageFit.None
    }

    setPainter(painter?: ImagePainter): void {
        if (this.drawer.painter !== painter) {
            this.drawer.painter = painter
            this.geometryCheck = true
            this.markFxDirty()
        }
    }

    setImageAlignment(alignment: Alignment = Alignment.Center): void {
        if (this.drawer.imageAlignment != alignment) {
            this.drawer.imageAlignment = alignment
            this.markFxDirty()
        }
    }

    setImageRtl(rtl: boolean = false): void {
        if (this.drawer.imageRtl != rtl) {
            this.drawer.imageRtl = rtl
            this.markFxDirty()
        }
    }

    setImageFit(imageFit: ImageFit = ImageFit.Contain): void {
        if (this.drawer.imageFit != imageFit) {
            this.drawer.imageFit = imageFit
            this.markFxDirty()
        }
    }

    setImageRepeat(imageRepeat: ImageRepeat = ImageRepeat.None): void {
        if (this.drawer.imageRepeat != imageRepeat) {
            this.drawer.imageRepeat = imageRepeat
            this.markFxDirty()
        }
    }

    setImageSampling(imageSampling: ImageSampling = ImageSampling.Linear): void {
        if (this.drawer.imageSampling != imageSampling) {
            this.drawer.imageSampling = imageSampling
            this.markFxDirty()
        }
    }

    setImageScaleFactor(factor: number = 1): void {
        if (this.drawer.imageScaleFactor != factor) {
            if (!isFinite(factor) || factor <= 0) throw new Error('illegal scale factor: ' + factor)
            this.drawer.imageScaleFactor = factor
            this.markFxDirty()
        }
    }

    setImageShadow(shadow?: Shadow): void {
        if (this.drawer.imageShadow != shadow) {
            this.drawer.imageShadow = shadow
            this.markFxDirty()
        }
    }

    setImageSize(size?: Size): void {
        if (this.drawer.imageSize != size) {
            this.drawer.imageSize = size
            this.markFxDirty()
        }
    }

    setImageOffset(offset?: Position): void {
        if (this.drawer.imageOffset != offset) {
            this.drawer.imageOffset = offset
            this.markFxDirty()
        }
    }

    setTileShift(tileShiftX: number = 0, tileShiftY: number = 0): void {
        if (this.drawer.imageRepeat === ImageRepeat.Both || this.drawer.imageRepeat === ImageRepeat.Horizontal) {
            tileShiftX = normalizeTileShift(tileShiftX, 'tile shift by X')
            if (this.drawer.tileShiftX != tileShiftX) {
                this.drawer.tileShiftX = tileShiftX
                this.markFxDirty()
            }
        }
        if (this.drawer.imageRepeat === ImageRepeat.Both || this.drawer.imageRepeat === ImageRepeat.Vertical) {
            tileShiftY = normalizeTileShift(tileShiftY, 'tile shift by Y')
            if (this.drawer.tileShiftY != tileShiftY) {
                this.drawer.tileShiftY = tileShiftY
                this.markFxDirty()
            }
        }
    }

    setOverlay(value: boolean = false): void {
        if (this.drawer.overlay != value) {
            this.drawer.overlay = value
            this.drawer.switchRecorder(
                (this.drawer.overlay && (this.style.foreground?.value ?? 0) !== 0)
                    ? RecorderType.InnerRaster
                    : RecorderType.Vector
            )
            this.markFxDirty()
        }
    }

    setImageOptions(options?: ImageOptions, keepAspectRatio: boolean = true, tiling: boolean = false): void {
        let imageFit = options?.imageFit
        if (imageFit === undefined && !keepAspectRatio) {
            imageFit = ImageFit.Fill
        } else if (options?.imageScaleFactor !== undefined) {
            imageFit = ImageFit.None
        }
        let imageRepeat = options?.imageRepeat
        if (imageRepeat === undefined && tiling) {
            imageRepeat = ImageRepeat.Both
        }
        this.setImageAlignment(options?.imageAlignment)
        this.setImageFit(imageFit)
        this.setImageRepeat(imageRepeat)
        this.setImageRtl(options?.imageRtl)
        this.setImageSampling(options?.imageSampling)
        this.setImageScaleFactor(options?.imageScaleFactor)
        this.setImageShadow(options?.imageShadow)
        this.setTileShift(options?.tileShiftX, options?.tileShiftY)
        this.setImageSize(options?.imageSize)
        this.setImageOffset(options?.imageOffset)
        this.setOverlay(options?.overlay)
    }

    constructor() {
        super(ComponentType.ImageCoreNode)
        this._drawer = new ImageDrawer()
    }

    get drawer(): ImageDrawer {
        return this._drawer as ImageDrawer
    }

    /**
     * Invoked when all children of the node are validated to apply style changes if needed.
     */
    override revalidateStyle(): void {
        super.revalidateStyle()
        if (this.geometryCheck) {
            this.geometryCheck = false
            // A painter affects geometry only if a wrapped policy is used. See `ImageLayout.measure`
            if (this.style.widthPolicy == SizePolicy.Wrapped
                || this.style.heightPolicy == SizePolicy.Wrapped
            ) {
                this.markGeometryDirty()
            }
        }
    }
}

function normalizeTileShift(shift: number, name: string): number {
    if (isFinite(shift)) return modulo(shift)
    throw new Error('invalid ' + name + ': ' + shift)
}

/**
 * Adds a node to the composition that lays out and draws the given image painter.
 * @param painter - an image painter that can draw its content within expected bounds
 * @param style - ability to modify style and behavior of the component
 */
@memo
export function ImageCore(
    painter: ImagePainter | undefined,
    style?: ImageStyle,
    @memo
    content?: () => void
): void {
    ImageAttach(painter, style, content)
}

@memo
export function ImageAttach(
    painter: ImagePainter | undefined,
    style: ImageStyle | undefined,
    @memo
    content: (() => void) | undefined,
    info: ComponentInfo = { name: "Image" },
    themeKey: string = "Image",
): void {
    NodeAttach(() => new ImageCoreNode(), (imageNode: ImageCoreNode) => {
        UseLayout(Layouts.Image)
        UseStyle({ clippable: true, focusable: false })
        UseStyle(ThemeStyle(themeKey))
        UseStyle(style)
        UseComponentInfo(info)
        imageNode.setImageOptions(style, style?.keepAspectRatio, style?.tiling)
        imageNode.setPainter(painter)
        content?.()
    })
}

/**
 * Adds a node to the composition that lays out and draws the specified image.
 * @param url - an URL to the image data
 * @param style - ability to modify style and behavior of the component
 */
@memo
export function Image(
    url: string,
    style?: ImageStyle,
    @memo
    content?: () => void
): void {
    const painter = imagePainterState(url)
    ImageCore(painter.value, style) {
        UseComponentInfo({name: "Image", hint: url})
        content?.()
    }
}

/**
 * Adds a node to the composition that lays out and draws the specified image.
 * @param size - required width and height of the image
 * @param url - an URL to the image data
 * @param style - ability to modify style and behavior of the component
 */
@memo
export function Icon(size: number, url: string, style?: ImageStyle): void {
    Image(url, style) {
        UseComponentInfo({name: "Icon", hint: url})
        UseStyle({
            width: size,
            height: size
        })
    }
}

/**
 * Adds a node to the composition that lays out and draws the specified path.
 * @param pathSpec - a string that specifies a path to draw
 * @param style - ability to modify style and behavior of the component
 */
@memo
export function ImageByPathSVG(
    pathSpec: string,
    style?: ImageStyle,
    @memo
    content?: () => void
): void {
    ImageAttach(
        pathPainterSVG(pathSpec),
        style,
        content,
        { name: "SVG Image", hint: pathSpec.substring(0, 20) },
        "Icon"
    )
}

@memo
export function ImageByPathPainter(
    pathPainter: ImagePainter,
    style?: ImageStyle,
    @memo
    content?: () => void
): void {
    ImageAttach(
        pathPainter,
        style,
        content,
        { name: "SVG Image", hint: pathPainter.width.toString() },
        "Icon"
    )
}

/**
 * Adds a node to the composition that lays out and draws the specified path.
 * @param size - required width and height of the image
 * @param pathSpec - a string that specifies a path to draw
 * @param style - ability to modify style and behavior of the component
 */
@memo
export function IconByPathSVG(size: number, pathSpec: string, style?: ImageStyle): void {
    // The info NAME is what semantics dumps/grasp trees surface as the node's
    // label, so it carries WHICH icon this is — the SvgIcons member name
    // ("Icon ArrowDown") over ImageCore's default "Image" (or a raw path
    // prefix, which reads as gibberish in a tree row). It must go through
    // ImageAttach's `info` param: a UseComponentInfo inside the content
    // closure attaches a SECOND ComponentInfo, and the semantic builder keeps
    // only the first — the name never reached the dump that way.
    const iconName: string = svgIconName(pathSpec) ?? pathSpec.substring(0, 20)
    ImageAttach(pathPainterSVG(pathSpec), style, (): void => {
        UseStyle({
            width: size,
            height: size
        })
    }, { name: `Icon ${iconName}` })
}

/**
 * Adds a node that draws several SVG paths, each in its own color, stacked in
 * one box — the multi-color counterpart of [IconByPathSVG]. Layers are drawn in
 * array order (later layers on top) and share one transform, so a small accent
 * layer (a check mark, an arrowhead) keeps its position inside its backdrop.
 * @param size - required width and height of the icon
 * @param layers - ordered list of (path, color) layers
 */
@memo
export function MultiColorIcon(size: int, layers: Array<IconColorLayer>): void {
    ImageAttach(pathPainterSVGMulti(layers), undefined, (): void => {
        UseStyle({
            width: size,
            height: size
        })
    }, { name: "MultiColor Icon" })
}

/**
 * Component to show an animated image (for example, an animated GIF or WEBP).
 *
 * @param url - an URL to the image data
 * @param style - ability to modify style and behavior of the component
 */
@memo
export function AnimatedImage(url: string, style?: ImageStyle,
    @memo
    content?: () => void
): void {
    let codecState = rememberMutableState<Codec | undefined>(undefined)
    RunEffect(url, (url: string) => {
        DataLoader.load(url).then(data => {
            let codec = Codec.makeFromData(data)
            // @SuppressWarnings("implicit-truthiness")
            if (codec)
                codecState.value = codec
            else
                console.log('cannot decode ' + url)
        }).catch((e) => {
            console.log('cannot load ' + url + ' error is ' + e)
            codecState.value = undefined
        })
    })
    if (codecState.value)
        FrameAnimationImpl(codecState.value!, style, content)
}

/**
 * Play an animation whose codec the caller already has.
 *
 * [AnimatedImage] fetches and decodes the URL itself. A caller that had to load
 * the bytes anyway — to find out whether they are animated at all — should not
 * pay for a second fetch and a second decode just to hand them back, so it
 * decodes once and passes the codec here.
 *
 * @param codec - a decoded animation; more than one frame makes it move
 * @param style - ability to modify style and behavior of the component
 */
@memo
export function AnimatedImageFromCodec(codec: Codec, style?: ImageStyle,
    @memo
    content?: () => void
): void {
    FrameAnimationImpl(codec, style, content)
}

function getFrameTimes(codec: Codec): int[] {
    if (codec.framesInfo.length == 0) {
        return [0]
    } else {
        return codec.framesInfo.map(frame => frame.duration)
    }
}

function getFrameLength(codec: Codec): int {
    return codec.framesInfo.length
}

@memo
function FrameAnimationImpl(codec: Codec, style?: ImageStyle,
    @memo
    content?: () => void
) {
    const state = rememberAnimatedState(() => frameAnimation(getFrameTimes(codec), index => index), true)
    const total = rememberMutableState(getFrameLength(codec))
    const bitmap = remember(() => {
        let result = Bitmap.make()
        result.allocPixelsRowBytes(codec.imageInfo, codec.imageInfo.width * 4)
        return result
    })
    Repeat(getFrameLength(codec), (index: int) => {
        const painter = rememberMutableState<ImagePainter | undefined>((): ImagePainter | undefined => {
            return undefined;
        })
        RunEffect(codec, (c: Codec) => {
            loadBitmapAsync(c, bitmap, index).then(value => {
                painter.value = new BitmapPainter(value)
                total.value--
            })
        })
        ImageCore(painter.value, style, () => {
            if (total.value > 0) {
                UseStyle({ zIndex: (index == state.value) ? 1 : 0 })
            } else {
                UseStyle({
                    zIndex: index,
                    visible: (index == state.value)
                })
            }
            content?.()
        })
    })
}

async function loadBitmapAsync(codec: Codec, bitmap: Bitmap, index: int): Promise<Bitmap> {
    codec.readPixels(bitmap, index, index - 1)
    const pixels = bitmap.pixels
    if (!pixels) {
        throw new Error("loadBitmapAsync: bitmap.pixels is null after readPixels")
    }
    const data = Data.makeZeroInitialized(pixels.size)
    bitmap.readPixelsToData(codec.imageInfo, bitmap.rowBytes, 0, 0, data)
    const current = Bitmap.make()
    current.allocPixelsRowBytes(codec.imageInfo, codec.imageInfo.width * 4)
    current.installPixels(codec.imageInfo, data, codec.imageInfo.width * 4)
    return current
}

function loadBitmapSync(codec: Codec, bitmap: Bitmap, index: int): Bitmap {
    codec.readPixels(bitmap, index, index - 1)
    const pixels = bitmap.pixels
    if (!pixels) {
        throw new Error("loadBitmapSync: bitmap.pixels is null after readPixels")
    }
    const data = Data.makeZeroInitialized(pixels.size)
    bitmap.readPixelsToData(codec.imageInfo, bitmap.rowBytes, 0, 0, data)
    const current = Bitmap.make()
    current.allocPixelsRowBytes(codec.imageInfo, codec.imageInfo.width * 4)
    current.installPixels(codec.imageInfo, data, codec.imageInfo.width * 4)
    return current
}
