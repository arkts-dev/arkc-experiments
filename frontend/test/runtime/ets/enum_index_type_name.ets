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


enum Color { Red = 1, Blue = 2 }
type Palette = Color;
namespace Shapes {
    export enum Shape { Circle = "round", Square = "angular" }
}

function colorName(color: Color): string { return Color[color]; }
function shapeName(shape: Shapes.Shape): string { return Shapes.Shape[shape]; }

function main(): void {
    arktest.assertEQ(colorName(Color.Blue), "Blue");
    arktest.assertEQ(shapeName(Shapes.Shape.Circle), "Circle");
    arktest.assertEQ(Color.values().length, 2);
    arktest.assertEQ(Palette.values().length, 2);
    arktest.assertEQ(Palette.Blue.getName(), "Blue");
    arktest.assertEQ(Shapes.Shape.values().length, 2);
    arktest.assertEQ(Color.Red.getName(), "Red");
}
