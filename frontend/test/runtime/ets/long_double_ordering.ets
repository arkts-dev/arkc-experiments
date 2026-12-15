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

function greater(x: long, y: double) {
    arktest.assertTrue(x > y);
    arktest.assertTrue(y < x);
    arktest.assertFalse(x <= y);
    arktest.assertFalse(y >= x);
}

function main() {
    greater(9007199254740993, 9007199254740992.0);
    greater(-9007199254740991, -9007199254740992.0);
    greater(-9223372036854775807, -9223372036854775808.0);
    greater(0, -0.5);
}
