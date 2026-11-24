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

let calls = 0;
const expected = new Error("branch");
function stop(): never { calls++; throw expected; }
function first(flag: boolean): int { return flag ? stop() : 5; }
function last(flag: boolean): int { return flag ? 7 : stop(); }
arktest.assertEQ(first(false), 5);
arktest.assertEQ(last(true), 7);
let caught = 0;
try { first(true); } catch (error) { arktest.assertTrue(error === expected); caught++; }
try { last(false); } catch (error) { arktest.assertTrue(error === expected); caught++; }
arktest.assertEQ(caught, 2);
arktest.assertEQ(calls, 2);
function unused(): int { calls += 100; return 3; }
function coalescing(): int { return stop() ?? unused(); }
try { coalescing(); } catch (error) { arktest.assertTrue(error === expected); caught++; }
arktest.assertEQ(caught, 3);
arktest.assertEQ(calls, 3);
