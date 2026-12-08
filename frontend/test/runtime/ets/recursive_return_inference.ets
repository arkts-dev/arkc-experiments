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

class GraphNode {
    children: GraphNode[] = [];

    collect(seen: Set<GraphNode>): Set<GraphNode> {
        if (seen.has(this)) return seen;
        seen.add(this);
        this.children.forEach((child: GraphNode) => { child.collect(seen); });
        return seen;
    }
}

function factorial(value: int): int {
    if (value <= 1) return 1;
    return value * factorial(value - 1);
}

function even(value: int): boolean {
    if (value == 0) return true;
    return odd(value - 1);
}

function odd(value: int): boolean {
    if (value == 0) return false;
    return even(value - 1);
}

function viaReference(stop: boolean): int {
    if (stop) return 1;
    let self: (value: boolean) => int = viaReference;
    return self(true);
}

function visitRemaining(n: int) {
    if (n <= 0) { return; }
    visitRemaining(n - 1);
}

class Applied<T> extends Base<T> {}
class Base<T> {
    touch(): void {}
    count(value: Applied<T>) {
        value.touch();
        return 3;
    }
}

function main(): void {
    let root = new GraphNode();
    let child = new GraphNode();
    root.children.push(child);
    child.children.push(root);
    let result = root.collect(new Set<GraphNode>());
    arktest.assertEQ(result.size, 2);
    arktest.assertTrue(result.has(root));
    arktest.assertTrue(result.has(child));
    arktest.assertEQ(factorial(5), 120);
    arktest.assertTrue(even(4));
    arktest.assertFalse(odd(4));
    arktest.assertEQ(viaReference(false), 1);
    visitRemaining(3);
    arktest.assertEQ(new Base<int>().count(new Applied<int>()), 3);
}
