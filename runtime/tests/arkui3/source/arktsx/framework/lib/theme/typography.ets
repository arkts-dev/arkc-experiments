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

import { FontFamily, FontLoader } from "../graphics/fonts"
import { TextOptions, textOptions } from "../components/text"
import {
    FontSlant,
    FontStyle,
    FontWeight,
    FontWidth,
} from "arktsx.graphics"

/*
A set of predefined text styles for theming.

Defines font settings for semantic text roles: headings (h1–h6),
subtitle, body, button, caption, overline. Used by [ThemeDescription]
to apply consistent typography across the app via the [Theme].

See also: [ThemeDescription], [Theme], [TextStyle], [TextOptions]
*/
export class Typography {
    public base: TextOptions
    public h1: TextOptions
    public h2: TextOptions
    public h3: TextOptions
    public h4: TextOptions
    public h5: TextOptions
    public h6: TextOptions
    public subtitle1: TextOptions
    public subtitle2: TextOptions
    public body1: TextOptions
    public body2: TextOptions
    public button: TextOptions
    public caption: TextOptions
    public overline: TextOptions

    /**
     * Constructor.
     *
     * @param defaultFontFamily - font family to use in all not set styles
     * @param h1 - style for the headline with the largest font size
     * @param h2 - style for the headline with the second largest font size
     * @param h3 - style for the headline with the third largest font size
     * @param h4 - style for the headline with the fourth largest font size
     * @param h5 - style for the headline with the fifth largest font size
     * @param h6 - style for the headline with the sixth largest font size
     * @param subtitle1 - style for the largest subtitle
     * @param subtitle2 - style for the smallest subtitle
     * @param body1 - style for the largest body
     * @param body2 - style for the smallest body
     * @param button - style for buttons
     * @param caption - style for caption (text with the small font size)
     * @param overline - style for overline (text with the small font size)
     * @returns the new typography
     */
   constructor(
        defaultFontFamily: FontFamily = FontFamily.Default,
        h1?: TextOptions,         // letterSpacing = (-1.5).sp
        h2?: TextOptions,         // letterSpacing = (-0.5).sp
        h3?: TextOptions,         // letterSpacing = 0.sp
        h4?: TextOptions,         // letterSpacing = 0.25.sp
        h5?: TextOptions,         // letterSpacing = 0.sp
        h6?: TextOptions,         // letterSpacing = 0.15.sp
        subtitle1?: TextOptions,  // letterSpacing = 0.15.sp
        subtitle2?: TextOptions,  // letterSpacing = 0.1.sp
        body1?: TextOptions,      // letterSpacing = 0.5.sp
        body2?: TextOptions,      // letterSpacing = 0.25.sp
        button?: TextOptions,     // letterSpacing = 1.25.sp
        caption?: TextOptions,    // letterSpacing = 0.4.sp
        overline?: TextOptions,   // letterSpacing = 1.5.sp
   ) {
        this.h1 = h1 ?? textOptions(60, FontStyle.make(FontWeight.LIGHT, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.h2 = h2 ?? textOptions(48, FontStyle.make(FontWeight.LIGHT, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.h3 = h3 ?? textOptions(40, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.h4 = h4 ?? textOptions(34, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.h5 = h5 ?? textOptions(24, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.h6 = h6 ?? textOptions(20, FontStyle.make(FontWeight.MEDIUM, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.subtitle1 = subtitle1 ?? textOptions(16, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.subtitle2 = subtitle2 ?? textOptions(14, FontStyle.make(FontWeight.MEDIUM, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.body1 = body1 ?? textOptions(16, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.body2 = body2 ?? textOptions(14, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.button = button ?? textOptions(14, FontStyle.make(FontWeight.MEDIUM, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.caption = caption ?? textOptions(12, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.overline = overline ?? textOptions(10, FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT), defaultFontFamily)
        this.base = textOptions()
        this.base.fontFamily = defaultFontFamily
   }
}
