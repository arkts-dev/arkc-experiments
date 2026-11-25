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

class ParentSelf {
    private calls: int = 0;
    self(): this { this.calls++; return this; }
    count(): int { return this.calls; }
    label(prefix: string = "base", ...parts: string[]): string {
        return prefix + ":" + parts.join("|");
    }
    tuple(prefix: string = "tuple", ...tail: [int, string]): string {
        return prefix + tail[0] + tail[1];
    }
    touch(value: int = 1, ...tail: int[]): void { this.calls += value + tail.length; }
    identity<T>(value: T): T { return value; }
}
class ChildSelf extends ParentSelf {
    override self(): this { throw new Error("virtual override"); }
    override label(prefix: string = "child", ...parts: string[]): string {
        throw new Error("virtual override");
    }
    override tuple(prefix: string = "child", ...tail: [int, string]): string {
        throw new Error("virtual override");
    }
    override touch(value: int = 1, ...tail: int[]): void { throw new Error("virtual override"); }
    // @SuppressWarnings("W0010")
    readonly fieldBound: (prefix?: string, ...parts: string[]) => string = super.label;
    read(): string { return "ok"; }
    bound(): () => ChildSelf { return super.self; }
    boundLabel(): (prefix?: string, ...parts: string[]) => string { return super.label; }
    boundTuple(): (prefix?: string, ...tail: [int, string]) => string { return super.tuple; }
    boundTouch(): (value?: int, ...tail: int[]) => void { return super.touch; }
    boundGeneric(): (value: string) => string { return super.identity<string>; }
}
function main() {
    const child = new ChildSelf();
    arktest.assertEQ(child.fieldBound(), "base:");
    const bound = child.bound();
    arktest.assertEQ(bound(), child);
    arktest.assertEQ(bound().read(), "ok");
    arktest.assertEQ(child.count(), 2);
    const label = child.boundLabel();
    arktest.assertEQ(label(), "base:");
    arktest.assertEQ(label(undefined, "a"), "base:a");
    arktest.assertEQ(label("p", "a", "b"), "p:a|b");
    const tuple = child.boundTuple();
    arktest.assertEQ(tuple("p", 2, "x"), "p2x");
    arktest.assertEQ(tuple(undefined, 3, "y"), "tuple3y");
    const touch = child.boundTouch();
    touch();
    touch(3, 4, 5);
    arktest.assertEQ(child.count(), 8);
    arktest.assertEQ(child.boundGeneric()("typed"), "typed");
}
