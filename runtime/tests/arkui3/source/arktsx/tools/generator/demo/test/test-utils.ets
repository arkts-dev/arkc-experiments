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

import { Assert } from '@koalaui/harness'
import { pointer } from '@koalaui/interop'
import { Rect, Vec2, Vec3, Vec4 } from 'arktsx.generator.demo'

export function assertFloatClose(actual: float, expected: float, eps: float = 0.0001f, msg?: string): void {
    const diff = Math.abs(actual - expected)
    Assert.isTrue(diff <= eps, msg ?? `float mismatch: actual=${actual}, expected=${expected}, diff=${diff}`)
}

export function assertDoubleClose(actual: double, expected: double, eps: double = 0.0001, msg?: string): void {
    const diff = Math.abs(actual - expected)
    Assert.isTrue(diff <= eps, msg ?? `double mismatch: actual=${actual}, expected=${expected}, diff=${diff}`)
}

export function assertPointerNotZero(ptr: pointer, msg?: string): void {
    Assert.isTrue(ptr != 0, msg ?? 'expected non-zero pointer')
}

export function assertVec2Close(actual: Vec2, expectedX: float, expectedY: float): void {
    assertFloatClose(actual.x, expectedX)
    assertFloatClose(actual.y, expectedY)
}

export function assertVec3Close(actual: Vec3, expectedX: float, expectedY: float, expectedZ: float): void {
    assertFloatClose(actual.x, expectedX)
    assertFloatClose(actual.y, expectedY)
    assertFloatClose(actual.z, expectedZ)
}

export function assertVec4Close(actual: Vec4, expectedX: float, expectedY: float, expectedZ: float, expectedW: float): void {
    assertFloatClose(actual.x, expectedX)
    assertFloatClose(actual.y, expectedY)
    assertFloatClose(actual.z, expectedZ)
    assertFloatClose(actual.w, expectedW)
}

export function assertRectClose(actual: Rect, left: float, top: float, right: float, bottom: float): void {
    assertFloatClose(actual.left, left)
    assertFloatClose(actual.top, top)
    assertFloatClose(actual.right, right)
    assertFloatClose(actual.bottom, bottom)
}
