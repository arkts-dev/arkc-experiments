/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

function foo<T>(a: (arg: T) => Promise<T>): Promise<void> {
    return (async (): Promise<void> => {
        const result = await Promise.resolve<T | undefined>(undefined);
        if (result !== undefined) {
            await a(result as T);
        } else {
            await a(undefined as T);
        }
        return undefined;
    })();
}

/* @@? 20:21 Warning Warning W369037: Unchecked cast from '(Awaited<T> - undefined)' to 'T'. */
/* @@? 22:21 Warning Warning W369037: Unchecked cast from 'undefined' to 'T'. */
