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

function transform<T, R>(value: T, callback: (value: T) => R): R {
    return callback(value);
}

function withHandler<R>(handler: (callback: (value: string) => string) => R): R {
    return handler((value: string) => value);
}

function main(): void {
    let text: string = transform('before', value => value.substring(1));
    arktest.assertEQ(text, 'efore');
    let length: int = transform('before', value => value.length);
    arktest.assertEQ(length, 6);
    // An explicit callback parameter also retains the existing inference path.
    let explicit: string = transform('before', (value: string) => value);
    arktest.assertEQ(explicit, 'before');
    // Named callback input exercises the reset helper's no-op path.
    let callback: (value: string) => string = (value: string) => value;
    arktest.assertEQ(transform('before', callback), 'before');
    // Recursive inference of a function parameter must not adopt its enclosing arrow's signature.
    let nested: string = withHandler((callback: (value: string) => string) => callback('before'));
    arktest.assertEQ(nested, 'before');
}
