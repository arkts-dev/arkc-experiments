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

class Letters implements Iterable<string> {
    $_iterator(): Iterator<string> { return ["a", "b"].$_iterator(); }
}
function local(value: int, input: Iterable<string>): string {
    const prefix = "local:";
    switch (value) {
        case 1:
            let result = "";
            for (const item of input) { result += prefix + item; }
            return result;
        default: return prefix;
    }
}
class Scoped {
    private prefix: string = "field:";
    collect(value: int, input: Iterable<string>): string {
        const suffix = ":end";
        switch (value) {
            case 1:
                let result = "";
                for (const item of input) { result += this.prefix + item + suffix; }
                return result;
            default: return suffix;
        }
    }
}
function main(): void {
    arktest.assertEQ(local(1, new Letters()), "local:alocal:b");
    arktest.assertEQ(local(0, new Letters()), "local:");
    arktest.assertEQ(new Scoped().collect(1, new Letters()), "field:a:endfield:b:end");
    arktest.assertEQ(new Scoped().collect(0, new Letters()), ":end");
}
