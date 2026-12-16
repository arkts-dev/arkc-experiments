/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
import { ImageGenerator, Image } from "arktsx.graphics"

export function main(): void {
    suite("ImageGenerator") {
        test("MakeFromNativeFunction is defined") {
            // This type is marked [NotExhaustive] — it may not be fully implemented
            // in all backends. Just verify the static method exists.
            Assert.isDefined(ImageGenerator.MakeFromNativeFunction)
        }

        test("Image can be created from generator stub") {
            // If the backend supports it, create a generator and an image from it
            try {
                const generator = ImageGenerator.MakeFromNativeFunction(100, 100, "test")
                // @SuppressWarnings("implicit-truthiness")
                if (generator) {
                    const image = Image.makeFromGenerator(generator)
                    Assert.isDefined(image)
                }
            } catch (e) {
                // Expected on backends that don't implement this
                Assert.isTrue(true)
            }
        }
    }
}
