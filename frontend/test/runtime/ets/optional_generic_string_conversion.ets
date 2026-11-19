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

class RelationOptionalFormatter<T> {
    format(value?: T): string {
        return value ? "value=" + value : "empty";
    }
}

function main(): void {
    const formatter = new RelationOptionalFormatter<string>();
    arktest.assertEQ(formatter.format("text"), "value=text");
    arktest.assertEQ(formatter.format(), "empty");
    arktest.assertEQ(new RelationOptionalFormatter<int>().format(3), "value=3");
}
