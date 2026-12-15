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

enum Value: double { Missing = 0.0 / 0.0 }

function nan(x: Any): float | double | undefined {
    if (x !== x) { return x; }
    return undefined;
}

function main() {
    arktest.assertTrue(nan(0.0 / 0.0) instanceof double);
    arktest.assertTrue(nan(0.0f / 0.0f) instanceof float);
    arktest.assertTrue(nan(Value.Missing) === undefined);
    arktest.assertTrue(nan(-0.0) === undefined);
    arktest.assertTrue(nan(null) === undefined);
}
