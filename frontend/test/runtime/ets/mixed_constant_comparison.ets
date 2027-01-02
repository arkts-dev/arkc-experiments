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

@interface Boundary {
    larger: boolean
}

@Boundary({larger: 9007199254740993 > 9007199254740992.0})
function main() {
    arktest.assertTrue(9223372036854775807 < 9223372036854775808.0);
    arktest.assertFalse(9223372036854775808.0 == 9223372036854775807);
    arktest.assertTrue(-9223372036854775808.0 == -9223372036854775808);
    arktest.assertTrue(16777217 > 16777216.0f);
    arktest.assertFalse(16777216.0f >= 16777217);
    arktest.assertFalse(16777217 == 16777216.0f);
    arktest.assertTrue(-16777217 < -16777216.0f);
    arktest.assertTrue(9007199254740993 > 9007199254740992.0);
}
