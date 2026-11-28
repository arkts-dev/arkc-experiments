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

function lookup(index: int): string | undefined {
    return index === 1 ? "one" : undefined;
}

function choose(count: int): string {
    let result = "";
    while (count > 0) {
        let selected: string | undefined = undefined;
        selected = lookup(count);
        if (selected === undefined) { selected = lookup(count + 1); }
        if (selected !== undefined) { result += selected; }
        count--;
    }
    return result;
}

function chooseGeneric<T extends Object>(count: int, get: (index: int) => T | undefined): T | undefined {
    let result: T | undefined = undefined;
    while (count > 0) {
        let selected: T | undefined = undefined;
        selected = get(count);
        if (selected === undefined) { selected = get(count + 1); }
        if (selected !== undefined) { result = selected; }
        count--;
    }
    return result;
}

function lookupArrow(index: int): ((arg: int) => string) | undefined {
    if (index === 1) { return (arg: int): string => "one"; }
    return undefined;
}

function chooseArrow(count: int): string {
    let result = "";
    while (count > 0) {
        let selected: ((arg: int) => string) | undefined = undefined;
        selected = lookupArrow(count);
        if (selected === undefined) { selected = lookupArrow(count + 1); }
        if (selected !== undefined) { result += selected(count); }
        count--;
    }
    return result;
}

function main(): void {
    arktest.assertEQ(choose(2), "one");
    arktest.assertEQ(choose(0), "");
    arktest.assertEQ(chooseGeneric<string>(2, lookup), "one");
    arktest.assertEQ(chooseGeneric<string>(0, lookup), undefined);
    arktest.assertEQ(chooseArrow(2), "one");
    arktest.assertEQ(chooseArrow(0), "");
}
