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

function apply<T, R>(value: T, callback: (value: T) => R): R {
    return callback(value);
}

function callbackFirst<T, R>(callback: (value: T) => R, value: T): R {
    return callback(value);
}

function main() {
    arktest.assertEQ(apply("abcd", value => value.length), 4);
    arktest.assertEQ(callbackFirst(value => value.length, "abc"), 3);
    arktest.assertEQ(callbackFirst(value => value, "abc"), "abc");
    arktest.assertEQ(apply("abcd", value => {
        let local = value;
        return local.length;
    }), 4);
    arktest.assertEQ(apply("abcd", text => apply(2, count => text.substring(0, count))), "ab");
}
