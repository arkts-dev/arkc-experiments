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

class GeneralMember {
    field: string | number | undefined = 42.0;
    value(): string | number | undefined { return 42.0; }
}

class LiteralMember {
    field: "a" | string | number | undefined;
    value(): "a" | string | number | undefined { return "a"; }
}

function member(first: boolean): GeneralMember | LiteralMember {
    if (first) { return new GeneralMember(); }
    return new LiteralMember();
}

function main(): void {
    arktest.assertEQ(member(true).field, 42.0);
    arktest.assertEQ(member(false).field, undefined);
    arktest.assertEQ(member(true).value(), 42.0);
    arktest.assertEQ(member(false).value(), "a");
}
