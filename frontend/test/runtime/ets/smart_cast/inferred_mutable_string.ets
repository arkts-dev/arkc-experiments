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

type Name = string;

function path(name: Name, take: boolean): string {
    if (name === "true" || name === "false") { return ""; }
    if ((name === "append" || name === "remove") && take) { return ""; }
    let result = name;
    result = result + ".end";
    return result;
}

function replace(input: string | int): string {
    if (input === "one" || input === "two") { return ""; }
    let value = input;
    value = "one";
    const written: "one" = value;
    return written;
}

function main() {
    arktest.assertEQ(path("root", false), "root.end");
    arktest.assertEQ(path("append", false), "append.end");
    arktest.assertEQ(path("remove", true), "");
    arktest.assertEQ(path("false", false), "");
    arktest.assertEQ(replace("start"), "one");
    arktest.assertEQ(replace(42), "one");
    arktest.assertEQ(replace("two"), "");
}
