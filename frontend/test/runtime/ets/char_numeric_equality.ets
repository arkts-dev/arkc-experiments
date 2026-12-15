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

function direct(c: char, i: int) {
    arktest.assertFalse(c == i);
    arktest.assertFalse(i === c);
    arktest.assertTrue(i != c);
    arktest.assertTrue(c !== i);
}

function erased<T>(c: T, n: Any) {
    arktest.assertFalse(c == n);
    arktest.assertFalse(n === c);
}

function truth(value: Any): boolean { return !!value; }

function main() {
    arktest.assertFalse(truth(c'\u0000'));
    arktest.assertTrue(truth(c'a'));
    const strings: Any[] = ["a"];
    arktest.assertFalse(strings.includes(c'a'));
    direct(c'a', 97);
    direct(c'\u0000', 0);
    erased<Any>(c'a', 97);
    erased<Object>(c'a', 97.0);
    erased<char>(c'a', 97.0f);
    arktest.assertFalse(c'a' === 97);
    arktest.assertTrue(c'a' == c'a');
}
