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

class Settings {
    static mode: string = "old";
    static { Settings.mode = "new"; }
    static saved: string = Settings.mode;
}

class Order {
    static trace: string = "a";
    static { Order.trace += "b"; }
    static finalPart: string = Order.append();

    static append(): string { Order.trace += "c"; return Order.trace; }
}

function main(): void {
    arktest.assertEQ(Settings.saved, "new");
    arktest.assertEQ(Settings.mode, "new");
    arktest.assertEQ(Order.finalPart, "abc");
    arktest.assertEQ(Order.trace, "abc");
}
