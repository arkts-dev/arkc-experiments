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

function invokeRest(callback: (first: int, ...remaining: int[]) => int): int {
    return callback(2, 5);
}

// A callback may ignore the remaining arguments or explicitly accept them.
arktest.assertEQ(invokeRest((first) => first), 2);
arktest.assertEQ(invokeRest((first: int, ...remaining: int[]) => first + remaining[0]), 7);
// The fixed parameter still obtains its contextual type beside an explicitly typed rest parameter.
arktest.assertEQ(invokeRest((first, ...remaining: int[]) => first + remaining[0]), 7);
