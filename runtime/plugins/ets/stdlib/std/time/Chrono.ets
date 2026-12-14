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

package std.time;

/**
 * Utility class for time measurement and clock access.
 */
export final class Chrono {
    /**
     * The number of nanoseconds in one millisecond.
     */
    public static readonly NS_PER_MS: long = 1000000;

    /**
     * Gets the current timestamp in nanoseconds.
     * @returns {long} Returns the number of nanoseconds elapsed since system start.
     */
    public static native nanoNow(): long;

    /**
     * Gets the current timestamp in milliseconds.
     * @returns {number} Returns the number of milliseconds elapsed since system start.
     */
    public static milliNow(): number {
        return (Chrono.nanoNow() / 1000000).toDouble();
    }

    /**
     * Gets the current process CPU time in nanoseconds.
     * @returns {long} Returns the CPU time (in nanoseconds) consumed by the current process.
     */
    public static native getCpuTime(): long;
}
