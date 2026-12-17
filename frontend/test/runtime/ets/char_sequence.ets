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

function check(value: CharSequence): void {
    arktest.assertEQ(value.getLength(), 5);
    for (let i = 0; i < value.getLength(); ++i) {
        arktest.assertEQ(value.charAt(i), "😀x42".charAt(i));
    }
    arktest.assertEQ(value.subSequence(2, 4).toString(), "x4");
    arktest.expectThrow(() => { value.charAt(5); });
    arktest.expectThrow(() => { value.subSequence(3, 2); });
    arktest.expectThrow(() => { value.subSequence(-1, 2); });
    arktest.expectThrow(() => { value.subSequence(0, 6); });
}

function main(): void {
    check("😀x42");
    const builder = new StringBuilder("😀").append(c'x').append(42);
    check(builder);
    const copy = builder.subSequence(0, builder.getLength());
    builder.append("!");
    arktest.assertEQ(copy.toString(), "😀x42");
    arktest.assertEQ("ab".substring(2, -1), "ab");
}
