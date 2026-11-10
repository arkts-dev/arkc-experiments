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

import { memo } from "arkui.incremental.runtime.annotations"
import {
    Color,
    Column,
    Image,
    ImageFit,
    RoundedCorners,
    SizePolicy,
    Text,
    ZStack,
} from "arktsx.ui"
import { currentSlideTheme } from "./theme"

// Image media only — video/audio live in av.ets so the codec stack loads lazily.
/** A framed image with the theme's corner radius and `fit` (Cover by default). */
@memo
export function SlideImage(
    url: string,
    width: int,
    height: int,
    radius: int | undefined = undefined,
    fit: ImageFit = ImageFit.Cover,
): void {
    const theme = currentSlideTheme()
    // width/height <= 0 means "stretch to fill the parent" (a grid cell), so the
    // image takes as much room as its quadrant offers, like a stretched video.
    // An explicit 0 size would zero the paint rect, so the fields are omitted.
    if (width <= 0 || height <= 0) {
        Image(url, {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            imageFit: fit,
            corners: RoundedCorners.dp(radius ?? theme.radius),
        })
    } else {
        Image(url, {
            width: width,
            height: height,
            imageFit: fit,
            corners: RoundedCorners.dp(radius ?? theme.radius),
        })
    }
}

/**
 * A whole slide given over to one rendered page, shown verbatim: the page is
 * bled to the design box rather than framed inside it.
 *
 * This is for a page rendered from another deck — most often a page of this
 * deck's own PDF export, re-inserted as a frozen "as designed" reference. The
 * raster already carries that page's title bar, margins, footer and branding,
 * so giving it a card, a caption or an inset nests one slide's furniture inside
 * another's: the outer slide's own title bar then sits above a picture of an
 * inner title bar, and the page's text shrinks to pay for furniture nobody
 * asked for. `contain` keeps the whole page visible when its aspect differs
 * from the design box, letterboxing against white rather than the slide's
 * background so the bars read as part of the page.
 *
 * Rasterize the source at the design box's own pixel size times the density you
 * want. For [SLIDE_WIDE] (1280x720) that is 96 dpi at 1:1 — a 960.5pt-wide PDF
 * page is 1280 CSS px at 96 dpi — so 192 dpi is exactly 2x, and denser rasters
 * stay sharp on a HiDPI display or when the export is zoomed.
 */
@memo
export function RenderedPageSlide(url: string): void {
    ZStack({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: Color.White,
    }) {
        // 0 size means "stretch to the parent" (see [SlideImage]), and a 0
        // radius keeps the page's own corners rather than rounding them.
        SlideImage(url, 0, 0, 0, ImageFit.Contain)
    }
}

/** An image with a muted caption underneath. */
@memo
export function SlideFigure(
    url: string,
    caption: string,
    width: int,
    height: int,
    radius: int | undefined = undefined,
): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: 12,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        SlideImage(url, width, height, radius)
        Text(caption, { fontSize: theme.captionSize, color: theme.textMuted })
    }
}
