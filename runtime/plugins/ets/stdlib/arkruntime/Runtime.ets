/*
 * Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

module arkruntime part

/**
 * Provides core functionality of ArkTS runtime.
 */
export final class Runtime {

    /**
     * Returns a hash code for the Object.
     *
     * @param { Object } o The object to calculate hash code for
     * @returns { int } The hash code of the object
     */
    public static native getHashCode(o: Object): int;

    /** Compares references without invoking value equality. */
    public static native isSameReference(a: Any, b: Any): boolean;

    /**
     * Returns a hash code for the Object. The hash code algorithm  depends
     *     on the actual type of the input parameter. Special algorithm is used for
     *     Byte, Short, Int, Long, Char, String. In other cases the result is same
     *     as getHashCode.
     *
     * @param { Object } o The object to calculate hash code for
     * @returns { long } The hash code of the object
     */
    public static native getHashCodeByValue(o: Any): long;

    /**
     * Check if the current platform is little-endian.
     *
     * @returns { boolean } Return true if it's a little-endian platform, otherwise return false
     */
    public native static isLittleEndianPlatform(): boolean;
}
