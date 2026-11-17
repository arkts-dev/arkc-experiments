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

type Producer<T> = () => T;
type Consumer<T> = (value: T) => T;

function produce<T>(producer: Producer<T>): T {
    return producer();
}

function transform<T>(producer: Producer<T>, consumer: Consumer<T>): T {
    return consumer(producer());
}

function apply<T, R>(transform: (value: T) => R, value: T): R {
    return transform(value);
}

enum Word { A = 'a' }

function nestedReturn(flag: boolean): string {
    return apply(x => apply((y): string => flag ? y : Word.A, x), 'x');
}

function nestedAssignment(flag: boolean): string {
    return apply(x => apply(y => {
        let result: string = flag ? y : Word.A;
        return result;
    }, x), 'x');
}

function echo(text: string): string { return text; }
function nestedInvocation(flag: boolean): string {
    return apply(x => apply(y => echo(flag ? y : Word.A), x), 'x');
}

function main() {
    arktest.assertEQ(nestedReturn(true), 'x');
    arktest.assertEQ(nestedReturn(false), 'a');
    arktest.assertEQ(nestedAssignment(true), 'x');
    arktest.assertEQ(nestedAssignment(false), 'a');
    arktest.assertEQ(nestedInvocation(true), 'x');
    arktest.assertEQ(nestedInvocation(false), 'a');
    arktest.assertEQ(apply((value) => value, 7), 7);
    arktest.assertEQ(apply((value) => value, 'x'), 'x');
    arktest.assertEQ(produce(() => 7), 7);
    arktest.assertEQ(produce(() => 'seven'), 'seven');
    arktest.assertEQ(transform(() => 7, (value) => produce(() => value + 1)), 8);
    arktest.assertEQ(transform(() => 'x', (value) => produce(() => value + 'y')), 'xy');
}
