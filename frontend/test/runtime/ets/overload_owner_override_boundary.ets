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

class OverloadBoundary {
    public static invoke(value: () => void): int {
        value();
        return OverloadBoundary.invoke(value as Object);
    }
    private static invoke(value: Object): int { return 7; }
}
function main(): void {
    let calls = 0;
    arktest.assertEQ(OverloadBoundary.invoke(() => { calls++; }), 7);
    arktest.assertEQ(calls, 1);
}
