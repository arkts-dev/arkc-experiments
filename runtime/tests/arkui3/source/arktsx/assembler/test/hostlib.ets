/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

/**
 * Host-side functions that *assembled* code calls back into. This file exists
 * to answer the load-bearing question of the runtime-synthesis design: can a
 * program assembled at runtime invoke a class that already lives in the app's
 * own (boot-linked) bytecode?
 *
 * Its compiled record name is derived from module path + class name:
 *   test/hostlib.ets  ->  arktsx.assembler.test.hostlib.HostMath
 * which is what the assembled `.pa` source declares as `<external>`.
 */
export class HostMath {
    static addToBase(a: int): int {
        return 40 + a
    }

    static greet(name: String): String {
        return "host says hi to " + name
    }
}
