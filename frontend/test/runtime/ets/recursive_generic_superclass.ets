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

class Wrap<T> { value: T | undefined = undefined; }
class Node<T> extends Wrap<Node<Array<T>>> {}

function base<T>(node: Node<T>): Wrap<Node<Array<T>>> { return node; }

function third<T>(head: Node<T>): Node<Array<Array<Array<T>>>> | undefined {
    const one = head.value;
    if (one === undefined) { return undefined; }
    const two = one.value;
    if (two === undefined) { return undefined; }
    return two.value;
}

function main(): void {
    const head = new Node<string>();
    const one = new Node<Array<string>>();
    const two = new Node<Array<Array<string>>>();
    const three = new Node<Array<Array<Array<string>>>>();
    base<string>(head).value = one;
    one.value = two;
    two.value = three;
    arktest.assertTrue(third<string>(head) === three);
}
