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

module app

import { memo, memo_entry, memo_intrinsic, memo_skip, memo_wrap } from 'arkui.incremental.runtime.annotations';
import { StateContext } from 'arkui.incremental.runtime.state';
import { Mapper, Increment, Base, Property, BaseAction, Handler, select, Left, Right } from 'memo_dispatch';
import { __context } from 'arkui.incremental.runtime.internals';
import { produced, ordinary } from 'memo_callbacks_producer';
import { renderLocals, renderNested, renderOptional } from 'memo_callable_provider';
import { invokeReference } from 'memo_method_reference';
import { invokeStored } from 'memo_stored_reference';
import { invokeInferred, tracked, conditional, perform } from 'memo_inferred_entry';

type Action<T> = @memo (x: T) => T;
let runs = 0;

@memo
function increment(value: int): int {
    ++runs;
    return value + 1;
}

@memo
function apply(value: int, @memo action: (x: int) => int): int {
    const saved = action;
    return saved(value);
}

@memo_intrinsic
function fallback(value: int, @memo callback?: (x: int) => int): int {
    if (callback === undefined) { return value; }
    return callback(value);
}

class Holder {
    @memo action: (x: int) => int;
    constructor(@memo fn: (x: int) => int) { this.action = fn; }

    @memo
    run(x: int): int { return this.action(x); }
}

@memo
function render(value: int, @memo_skip extra: int = 1): int {
    let count = extra;
    const stored = increment;
    const holder = new Holder(stored);
    const nested = (): int => holder.run(value);
    const result = apply(nested(), (x: int): int => { count++; return x + count; });
    return fallback(result);
}

@memo_entry
function enter(__memo_context: StateContext, __memo_id: int): int {
    const inside = (): StateContext => __context();
    arktest.assertEQ(inside(), __memo_context);
    return render(39);
}

@memo
function decorate<T>(fn: Action<T>): Action<T> { return fn; }

@memo_entry
function returned(__memo_context: StateContext, __memo_id: int): int {
    const fn = decorate<int>((x: int) => increment(x));
    return fn(41);
}

@memo_entry
function defaults(__memo_context: StateContext, __memo_id: int): int {
    const stored = produced;
    return stored();
}

let defaultCalls = 0;

function nextDefault(): int {
    defaultCalls += 1;
    return defaultCalls;
}

@memo
function current(value: int = nextDefault()): int {
    return value;
}

@memo_entry
function readDefault(__memo_context: StateContext, __memo_id: int): int {
    return current();
}

@memo
function adjust(value: int): int {
    const read = (): int => value;
    value++;
    return read();
}

@memo
function throughClosure(value: int): int {
    const nested = (): int => apply(value, (x: int): int => adjust(x));
    return nested();
}

@memo_entry
function nestedCache(__memo_context: StateContext, __memo_id: int, value: int): int {
    return throughClosure(value);
}

interface OrdinaryMethod { read(): int; }
interface MemoMethod { @memo read(value: int): int; }

@memo
function throughMethod(value: int): int {
    const ordinary: OrdinaryMethod = {
        read(): int { return apply(value, (x: int): int => adjust(x)); }
    };
    return ordinary.read();
}

@memo_entry
function methods(__memo_context: StateContext, __memo_id: int): int {
    const operation: MemoMethod = {
        read(value: int): int { return throughMethod(value); }
    };
    return operation.read(41);
}

@memo
function computed(@memo_wrap value: int): int { return value; }

@memo
function writtenArgument(value: int): int {
    let count = value;
    const result = computed(++count);
    return result + count;
}

@memo_entry
function mutate(__memo_context: StateContext, __memo_id: int): int {
    return writtenArgument(20);
}

class Layout {
    readonly bias: int;
    constructor(bias: int) { this.bias = bias; }

    @memo
    measure(value: int): int {
        return computed(value) + computed(this.bias) + computed(increment(value));
    }
}

@memo_entry
function measure(__memo_context: StateContext, __memo_id: int, layout: Layout, value: int): int {
    return layout.measure(value);
}

class Twice extends Base<int> {
    @memo override transform(value: int): int { return value * 2; }
}

class PlainAction extends BaseAction {
    action(): int { return 1; }
}

@memo
function half(): int { return 21; }

function add(left: int, right: int): int { return left + right; }

@memo
function chooseReceiver(model: Left | Right): int {
    // @SuppressWarnings("union-call")
    return model.render((x: int): int => x + 1);
}

@memo_entry
function dispatch(__memo_context: StateContext, __memo_id: int, mapper: Mapper<int>, base: Base<int>,
                  action: BaseAction): int {
    arktest.assertEQ(chooseReceiver(new Left()) + chooseReceiver(new Right()), 42);
    const plainHandler: Handler<int> = (v: int): int => v + 1;
    arktest.assertEQ(plainHandler(41), 42);
    arktest.assertEQ(select(half) + select(add), 42);
    const property = new Property();
    property.action = (value: int): int => base.transform(value);
    const plain = new PlainAction();
    arktest.assertEQ(plain.action() + action.action(), 42);
    return property.action(mapper.map(20));
}

function main(): void {
    const context = new StateContext();
    arktest.assertEQ(dispatch(context, 151, new Increment(), new Twice(), new PlainAction()), 42);
    arktest.assertEQ(enter(context, 42), 42);
    arktest.assertEQ(enter(context, 42), 42);
    arktest.assertEQ(runs, 1);
    arktest.assertEQ(nestedCache(context, 87, 41), 42);
    arktest.assertEQ(nestedCache(context, 87, 19), 20);
    arktest.assertEQ(methods(context, 91), 42);
    arktest.assertEQ(returned(context, 79), 42);
    arktest.assertEQ(defaults(context, 80), 20);
    // The omitted argument changes even when the context and call ID are unchanged.
    arktest.assertEQ(readDefault(context, 81), 1);
    arktest.assertEQ(readDefault(context, 81), 2);
    arktest.assertEQ(defaultCalls, 2);
    arktest.assertEQ(ordinary(), 31);
    arktest.assertEQ(renderLocals(context, 311, 5), 711);
    arktest.assertEQ(renderNested(context, 337, 5), 15);
    arktest.assertEQ(renderOptional(context, 401, 5), 5181);
    arktest.assertEQ(invokeReference(context, true), 42);
    arktest.assertEQ(invokeReference(context, false), 42);
    arktest.assertEQ(invokeStored(context), 42);
    arktest.assertEQ(invokeInferred(context, 7), 42);
    arktest.assertEQ(tracked(context, 12, 41), 42);
    arktest.assertEQ(conditional(context, 13, true, 42), 42);
    perform(context, 18, false);
    arktest.assertEQ(mutate(context, 60), 42);
    const layout = new Layout(3);
    arktest.assertEQ(measure(context, 61, layout, 19), 42);
    arktest.assertEQ(measure(context, 61, layout, 20), 44);
}
