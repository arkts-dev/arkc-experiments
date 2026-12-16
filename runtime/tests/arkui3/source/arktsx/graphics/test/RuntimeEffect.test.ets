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

import { Assert, suite, test } from "@koalaui/harness"
import {
    Blender,
    ColorFilter,
    Data,
    Mat33,
    Paint,
    RuntimeEffect,
    Shader,
    Surface
} from "arktsx.graphics"
import { makeShader, makeColorFilter, makeBlender } from "arktsx.graphics/extensions"
import { peekPixels_, toUnsigned } from "./test-utils"

type RuntimeEffectChild = Shader | ColorFilter | Blender
type RuntimeEffectChildren = Array<RuntimeEffectChild>


// Original TypeScript version was async and included writeImages for debugging
function checkShader(shader: Shader | undefined, surface: Surface, samples: int[]): void {
    Assert.isTrue(shader !== undefined)
    checkPixels(surface, samples, (p: Paint) => {
        p.shader = shader!
    })
}

// Original TypeScript version was async and included writeImages for debugging
function checkColorFilter(filter: ColorFilter | undefined, surface: Surface, samples: int[]): void {
    Assert.isTrue(filter !== undefined)
    checkPixels(surface, samples, (p: Paint) => {
        p.colorFilter = filter!
    })
}

// Original TypeScript version was async and included writeImages for debugging
function checkBlender(blender: Blender | undefined, surface: Surface, samples: int[]): void {
    Assert.isTrue(blender !== undefined)
    checkPixels(surface, samples, (p: Paint) => {
        p.blender = blender!
    })
}

function checkPixels(surface: Surface, samples: int[], painter: (p: Paint) => void): void {
    const paint = Paint.make()
    painter(paint)
    surface.canvas.drawPaint(paint)
    const image = surface.makeImageSnapshot()
    const pixmap = image.peekPixels_()
    Assert.isTrue(pixmap !== undefined)
    Assert.equal(pixmap!.info.width * pixmap.info.height, samples.length)
    for (let x = 0; x < pixmap.info.width; ++x) {
        for (let y = 0; y < pixmap.info.height; ++y) {
            Assert.equal(toUnsigned(pixmap.getColor(x, y)), samples[x * pixmap.info.width + y], `x=${x} y=${y}`)
        }
    }
}

export function main(): void {
    suite("RuntimeEffect") {
        test("Can be created with bad sksl") {
            const skslBad = "TEST"
            const skslError = "error: 1: no type named 'TEST'\nTES\n^^^^\n1 error\n"
            // Shader.
            let threw = false
            try {
                RuntimeEffect.makeForShader(skslBad)
            } catch (e) {
                threw = true
            }
            Assert.isTrue(threw, "makeForShader should throw for bad SKSL")
            // Note: In ArkTS, bad SKSL causes exception instead of returning undefined

            // ColorFilter.
            threw = false
            try {
                RuntimeEffect.makeForColorFilter(skslBad)
            } catch (e) {
                threw = true
            }
            Assert.isTrue(threw, "makeForColorFilter should throw for bad SKSL")

            // Blender.
            threw = false
            try {
                RuntimeEffect.makeForBlender(skslBad)
            } catch (e) {
                threw = true
            }
            Assert.isTrue(threw, "makeForBlender should throw for bad SKSL")
        }

        test("Shader can be created") {
            const sksl1 = `
                half4 main(vec2 coord) {
                    return half4(1);
                }
            `
            let effect = RuntimeEffect.makeForShader(sksl1)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            // TODO: In TypeScript: assert.deepEqual(result.error, "")
            // ArkTS may not expose error field
            let shader = effect.makeShader(undefined, undefined, undefined)
            Assert.isTrue(shader !== undefined)
        }

        test("ColorFilter can be created") {
            const sksl1 = `
                vec4 main(vec4 color) {
                    return color;
                }
            `
            let effect = RuntimeEffect.makeForColorFilter(sksl1)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            // TODO: In TypeScript: assert.deepEqual(result.error, "")
            let filter = effect.makeColorFilter(undefined)
            Assert.isTrue(filter !== undefined)
            // In TypeScript: assert.instanceOf(filter, ColorFilter)
        }

        test("Blender can be created") {
            const sksl1 = `
                vec4 main(vec4 color1, vec4 color2) {
                    return color1 + color2;
                }
            `
            let effect = RuntimeEffect.makeForBlender(sksl1)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            // TODO: In TypeScript: assert.deepEqual(result.error, "")
            let blender = effect.makeBlender(undefined)
            Assert.isTrue(blender !== undefined)
            // In TypeScript: assert.instanceOf(blender, Blender)
        }

        test("Complex create") {
            const shaderSksl = `
                vec4 main(float2 coord) {
                    return vec4(1);
                }
            `
            const filterSksl = `
                vec4 main(vec4 color) {
                    return color;
                }
            `
            const blenderSksl = `
                vec4 main(vec4 color1, vec4 color2) {
                    return color1 + color2;
                }
            `
            const commonSks = `
                uniform shader sh;
                uniform colorFilter fl;
                uniform blender bl;
                uniform int sel;
            `
            const sharedRE = RuntimeEffect.makeForShader(shaderSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(sharedRE, undefined)
            const shader = sharedRE.makeShader(undefined, undefined, undefined)
            Assert.isTrue(shader !== undefined)
            const filterRE = RuntimeEffect.makeForColorFilter(filterSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(filterRE, undefined)
            const filter = filterRE.makeColorFilter(undefined)
            Assert.isTrue(filter !== undefined)
            const blenderRE = RuntimeEffect.makeForBlender(blenderSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(blenderRE, undefined)
            const blender = blenderRE.makeBlender(undefined)
            Assert.isTrue(blender !== undefined)
            const children: Array<Shader | ColorFilter | Blender> = [shader!, filter!, blender!]

            // Make complex shader.
            const shaderRE2 = RuntimeEffect.makeForShader(commonSks + shaderSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(shaderRE2, undefined)
            const shader2 = shaderRE2.makeShader(
                Data.makeFromBytes(new Uint8Array([1, 0, 0, 0]).buffer, 0, 4),
                children, Mat33.makeTranslate(10, 0)
            )
            Assert.isTrue(shader2 !== undefined)

            // Make complex color filter.
            const filterRE2 = RuntimeEffect.makeForColorFilter(commonSks + filterSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(filterRE2, undefined)
            const filter2 = filterRE2.makeColorFilter(
                Data.makeFromBytes(new Uint8Array([1, 0, 0, 0]).buffer, 0, 4), children
            )
            Assert.isTrue(filter2 !== undefined)

            // Make complex blender.
            const blenderRE2 = RuntimeEffect.makeForBlender(commonSks + blenderSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(blenderRE2, undefined)
            const blender2 = blenderRE2.makeBlender(
                Data.makeFromBytes(new Uint8Array([1, 0, 0, 0]).buffer, 0, 4), children
            )
            Assert.isTrue(blender2 !== undefined)
        }

        test("Shader test") {
            const surface2x2 = Surface.makeRasterN32Premul(2, 2)
            const surface3x3 = Surface.makeRasterN32Premul(3, 3)

            // Simple shader.
            const sksl0 = `
                half4 main(float2 coord) {
                    half4 white = half4(1);
                    half4 red = half4(1, 0, 0, 1);
                    half4 green = half4(0, 1, 0, 1);
                    half4 blue = half4(0, 0, 1, 1);
                    return coord.x < 1 ? (coord.y < 1 ? red : green) : (coord.y < 1 ? blue : white);
                }
            `
            let effect = RuntimeEffect.makeForShader(sksl0)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            let shader = effect.makeShader(undefined, undefined, undefined)
            checkShader(shader, surface2x2, [0xffff0000.toInt(), 0xff00ff00.toInt(), 0xff0000ff.toInt(), 0xffffffff.toInt()])

            // Shader with uniform.
            const sksl1 = `
                uniform int colorByte;
                half4 main(float2 coord) {
                    float color = float(colorByte) / 255;
                    half4 white = half4(color, color, color, 1);
                    half4 red = half4(color, 0, 0, 1);
                    half4 green = half4(0, color, 0, 1);
                    half4 blue = half4(0, 0, color, 1);
                    return coord.x < 1 ? (coord.y < 1 ? red : green) : (coord.y < 1 ? blue : white);
                }
            `
            effect = RuntimeEffect.makeForShader(sksl1)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            shader = effect.makeShader(undefined, undefined, undefined)
            Assert.isTrue(shader === undefined)
            const brightness1 = Data.makeFromBytes(new Uint8Array([1, 0, 0, 0]).buffer, 0, 4)
            shader = effect.makeShader(brightness1, undefined, undefined)
            checkShader(shader, surface2x2, [0xff010000.toInt(), 0xff000100.toInt(), 0xff000001.toInt(), 0xff010101.toInt()])

            const brightness2 = Data.makeFromBytes(new Uint8Array([255, 0, 0, 0]).buffer, 0, 4)
            shader = effect.makeShader(brightness2, undefined, undefined)
            checkShader(shader, surface2x2, [0xffff0000.toInt(), 0xff00ff00.toInt(), 0xff0000ff.toInt(), 0xffffffff.toInt()])

            // Shader with child.
            const sksl2 = `
                uniform shader image;
                half4 main(float2 coord) {
                    return image.eval(coord) / 2;
                }
            `
            effect = RuntimeEffect.makeForShader(sksl2)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            const child: Array<Shader | ColorFilter | Blender> = [shader!]
            shader = effect.makeShader(undefined, child, undefined)
            checkShader(shader, surface2x2, [0xffff0000.toInt(), 0xff00ff00.toInt(), 0xff0000ff.toInt(), 0xffffffff.toInt()])

            // Shader with matrix.
            effect = RuntimeEffect.makeForShader(sksl0)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            const rotate180 = Mat33.makeRotate(180, 1, 1)
            shader = effect.makeShader(undefined, undefined, rotate180)
            checkShader(shader, surface3x3, [
                0xffffffff.toInt(), 0xff0000ff.toInt(), 0xff0000ff.toInt(),
                0xff00ff00.toInt(), 0xffff0000.toInt(), 0xffff0000.toInt(),
                0xff00ff00.toInt(), 0xffff0000.toInt(), 0xffff0000.toInt()
            ])

            // Complex shader.
            const filterSksl = `
                vec4 main(vec4 color) {
                    return color / 2;
                }
            `
            const blenderSksl = `
                vec4 main(vec4 color1, vec4 color2) {
                    return color1 + color2;
                }
            `
            const complexSksl = `
                uniform int colorByte;
                uniform shader sh;
                uniform colorFilter fl;
                uniform blender bl;
                half4 main(float2 coord) {
                    float color = float(colorByte) / 255;
                    return bl.eval(fl.eval(sh.eval(coord)), vec4(color, color, color, color));
                }
            `
            const filterEffect = RuntimeEffect.makeForColorFilter(filterSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(filterEffect, undefined)
            const filter = filterEffect.makeColorFilter(undefined)
            Assert.isTrue(filter !== undefined)
            const blenderEffect = RuntimeEffect.makeForBlender(blenderSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(blenderEffect, undefined)
            const blender = blenderEffect.makeBlender(undefined)
            Assert.isTrue(blender !== undefined)
            const children: Array<Shader | ColorFilter | Blender> = [shader!, filter!, blender!]
            effect = RuntimeEffect.makeForShader(complexSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            shader = effect.makeShader(brightness1, children, rotate180)
            const samples = [
                0xffff8080.toInt(), 0xff018080.toInt(), 0xff018080.toInt(),
                0xff018080.toInt(), 0xffff8080.toInt(), 0xffff8080.toInt(),
                0xff018080.toInt(), 0xffff8080.toInt(), 0xffff8080.toInt()
            ]
            checkShader(shader, surface3x3, samples)
        }

        test("Color filter test") {
            const surface = Surface.makeRasterN32Premul(2, 2)

            // Simple color filter.
            const sksl1 = `
                vec4 main(vec4 color) {
                    return vec4(1, 0.5, 0.25, 1);
                }
            `
            let effect = RuntimeEffect.makeForColorFilter(sksl1)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            const filter = effect.makeColorFilter(undefined)
            checkColorFilter(filter, surface, [0xffff8040.toInt(), 0xffff8040.toInt(), 0xffff8040.toInt(), 0xffff8040.toInt()])

            // Complex color filter.
            const shaderSksl = `
                vec4 main(float2 coord) {
                    return vec4(0, 0.5, 0.75, 1);
                }
            `
            effect = RuntimeEffect.makeForShader(shaderSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            const shader = effect.makeShader(undefined, undefined, undefined)
            const blenderSksl = `
                vec4 main(vec4 color1, vec4 color2) {
                    return color1 + color2;
                }
            `
            effect = RuntimeEffect.makeForBlender(blenderSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            const blender = effect.makeBlender(undefined)
            const sksl2 = `
                uniform int a;
                uniform shader sh;
                uniform colorFilter fl;
                uniform blender bl;
                vec4 main(vec4 color) {
                    vec4 mix = bl.eval(fl.eval(color), sh.eval(float2(0)));
                    mix.a = float(a);
                    return mix;
                }
            `
            effect = RuntimeEffect.makeForColorFilter(sksl2)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            const data = Data.makeFromBytes(new Uint8Array([4, 0, 0, 0]).buffer, 0, 4)
            const filter2 = effect.makeColorFilter(data, [shader!, filter!, blender!])
            checkColorFilter(filter2, surface, [0xffffffff.toInt(), 0xffffffff.toInt(), 0xffffffff.toInt(), 0xffffffff.toInt()])
        }

        test("Blender test") {
            const surface = Surface.makeRasterN32Premul(2, 2)

            // Simple blender.
            const sksl1 = `
                vec4 main(vec4 color1, vec4 color2) {
                    return vec4(1, 0, 0, 1) + color1 + color2;
                }
            `
            let effect = RuntimeEffect.makeForBlender(sksl1)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            const blender = effect.makeBlender(undefined)
            checkBlender(blender, surface, [0xffff0000.toInt(), 0xffff0000.toInt(), 0xffff0000.toInt(), 0xffff0000.toInt()])

            // Complex blender.
            const shaderSksl = `
                vec4 main(float2 coord) {
                    return vec4(0, 1, 0, 1);
                }
            `
            effect = RuntimeEffect.makeForShader(shaderSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            const shader = effect.makeShader(undefined, undefined, undefined)
            const filterSksl = `
                vec4 main(vec4 color) {
                    return vec4(0, 0, 1, 1);
                }
            `
            effect = RuntimeEffect.makeForColorFilter(filterSksl)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            const filter = effect.makeColorFilter(undefined)
            const sksl2 = `
                uniform int div;
                uniform shader sh;
                uniform colorFilter fl;
                uniform blender bl;
                vec4 main(vec4 color1, vec4 color2) {
                    vec4 mix = bl.eval(fl.eval(color1), sh.eval(float2(0)));
                    return mix / float(div);
                }
            `
            effect = RuntimeEffect.makeForBlender(sksl2)
            Assert.notStrictEqual<RuntimeEffect | undefined>(effect, undefined)
            const data = Data.makeFromBytes(new Uint8Array([2, 0, 0, 0]).buffer, 0, 4)
            const blender2 = effect.makeBlender(data, [shader!, filter!, blender!])
            checkBlender(blender2, surface, [0xff808080.toInt(), 0xff808080.toInt(), 0xff808080.toInt(), 0xff808080.toInt()])
        }
    }
}
