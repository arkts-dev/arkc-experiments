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

function stop(): never { throw new Error("stop"); }
function halted() {
    return stop() == 1 ? halted() : halted();
}
function switchResult(flag: boolean, enter: boolean) {
    if (flag) { return 1; }
    if (enter) {
        switch (new Object()) {
            case stop(): break;
            case switchResult(true, false): break;
        }
    }
    return "done";
}
function main() {
    let stopped = false;
    try { halted(); } catch (error) { stopped = true; }
    arktest.assertTrue(stopped);
    arktest.assertEQ(switchResult(true, false), 1);
    arktest.assertEQ(switchResult(false, false), "done");
    stopped = false;
    try { switchResult(false, true); } catch (error) { stopped = true; }
    arktest.assertTrue(stopped);
}
