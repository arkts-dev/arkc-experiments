/**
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

module arkui.incremental.runtime
import { StateContext, Input } from 'arkui.incremental.runtime.state';
import { memo, memo_intrinsic } from 'arkui.incremental.runtime.annotations';
import { __context, __id } from 'arkui.incremental.runtime.internals';
import { memoEntry2 } from 'arkui.incremental.runtime.memo.entry';
import { TestNode } from 'arkui.incremental.runtime.memo.testing';
export { StateContext } from 'arkui.incremental.runtime.state';
export { TestNode } from 'arkui.incremental.runtime.memo.testing';

export function mutableState<T>(value: T): Input<T> { return new Input<T>(value); }
@memo
export function remember<T>(make: () => T): T { return make(); }
@memo
export function rememberMutableState<T>(make: () => T): Input<T> { return mutableState<T>(make()); }

@memo_intrinsic
export function RepeatByArray<T>(items: Array<T>, key: (item: T, index: int) => int,
                                 @memo draw: (item: T, index: int) => void): void {
    for (let i = 0; i < items.length; i++) {
        memoEntry2<T, int, void>(__context(), __id() + key(items[i], i), draw, items[i], i);
    }
}

export class Manager {
    updatableNode<T extends TestNode>(root: T, draw: (ctx: StateContext) => void): T {
        const context = new StateContext();
        context.node = root;
        root.draw = () => { draw(context); };
        return root;
    }
}
export function initCurrentStateManager(enabled: boolean): void {}
export function getCurrentStateManager(): Manager { return new Manager(); }
export function testTick(root: TestNode): void { root.draw(); }
export { memoEntry1 } from 'arkui.incremental.runtime.memo.entry';
