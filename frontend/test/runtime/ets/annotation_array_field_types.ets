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

import { Type } from "arkruntime";

enum Tag { FIRST, SECOND }
enum Fraction: double { HALF = 1.0 / 2.0 }
enum Large: long { LIMIT = 4294967296 + 1 }
type Count = int;

@interface Fields {
    counts: Count[]
    limit: Large
    ratio: Fraction
    longs: ValueArray<long>
    chars: ValueArray<char>
    words: string[]
    tags: FixedArray<Tag | undefined>
    fractions: Fraction[]
}

@Fields({counts: [1 + 2, 4], tags: [Tag.SECOND], limit: Large.LIMIT, ratio: Fraction.HALF,
         longs: [4294967297], chars: [c'A'], words: ["explicit"], fractions: [Fraction.HALF]})
class Explicit {}
@Fields({counts: [1, 1 + 1], limit: Large.LIMIT, ratio: Fraction.HALF, longs: [4294967297],
         chars: [c'A'], words: ["default"], tags: [Tag.FIRST], fractions: [Fraction.HALF]})
class InDeclarationOrder {}

function main(): void {
    const owner = Type.from<Explicit>();
    const name = owner.getName();
    const fields = owner.getLinker().loadClass(name.substring(0, name.lastIndexOf(".") + 1) + "Fields");
    arktest.assertEQ(fields.getInstanceField("counts")!.getType().getFixedArrayComponentType(), Type.PRIMITIVE_INT);
    arktest.assertFalse(Type.from<Count[]>().isFixedArray());
    arktest.assertEQ(fields.getInstanceField("longs")!.getType().getFixedArrayComponentType(), Type.PRIMITIVE_LONG);
    arktest.assertEQ(fields.getInstanceField("chars")!.getType().getFixedArrayComponentType(), Type.PRIMITIVE_CHAR);
    arktest.assertEQ(fields.getInstanceField("words")!.getType().getFixedArrayComponentType(), Type.from<string>());
    arktest.assertEQ(fields.getInstanceField("tags")!.getType().getFixedArrayComponentType(), Type.from<Tag>());
}
