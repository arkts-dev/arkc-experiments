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

class Node { value: int = 1; }
class Child extends Node { extra: int = 2; }
class Holder<T extends Node> {
    node: T;
    constructor(node: T) { this.node = node; }
}
class Layout<T extends Node> {
    create(node: T): Holder<T> { return new Holder<T>(node); }
    value(node: T): int { return node.value; }
    touch(node: T): void { node.value++; }
}
class ChildLayout extends Layout<Child> {
    override create(node: Child): Holder<Child> { return new Holder<Child>(node); }
    override value(node: Child): int { return node.extra; }
    override touch(node: Child): void { node.value += node.extra; }
}
class View<T extends Node> {
    node: T;
    constructor(node: T) { this.node = node; }
    get holder(): Holder<T> { return new Holder<T>(this.node); }
}
class ChildView extends View<Child> {
    constructor(node: Child) { super(node); }
    override get holder(): Holder<Child> { return new Holder<Child>(this.node); }
}

function checkLayout(layout: Layout<Child>, node: Child): void {
    const result = layout.create(node);
    arktest.assertEQ(result.node, node);
    arktest.assertEQ(result.node.extra, 2);
    arktest.assertEQ(layout.value(node), 2);
    layout.touch(node);
    arktest.assertEQ(node.value, 3);
}
function checkView(view: View<Child>, node: Child): void {
    arktest.assertEQ(view.holder.node, node);
    arktest.assertEQ(view.holder.node.extra, 2);
}

const node = new Child();
checkLayout(new ChildLayout(), node);
checkView(new ChildView(node), node);
