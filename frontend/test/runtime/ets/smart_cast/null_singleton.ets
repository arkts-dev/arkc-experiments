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

function isNull(value: Any): boolean {
    if (value instanceof Null) {
        return value === null ? true : false;
    }
    return false;
}

function nil(value: Any): null | undefined {
    if (value instanceof Null | undefined) { return value; }
    return undefined;
}

function main() {
    arktest.assertTrue(nil(null) === null);
    arktest.assertTrue(nil(undefined) === undefined);
    arktest.assertTrue(nil(new Object()) === undefined);
    arktest.assertTrue(isNull(null));
    arktest.assertFalse(isNull(undefined));
    arktest.assertFalse(isNull(new Object()));
}
