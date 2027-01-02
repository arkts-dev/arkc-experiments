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

enum Tag { FIRST, SECOND }
type Count = int;
@interface Valid {
    counts: Count[]
    switches: ValueArray<boolean>
    words: FixedArray<string | undefined>
    tags: FixedArray<Tag | undefined>
}

@interface Invalid {
    /* @@ boxed */boxed: FixedArray<Int | undefined>
    /* @@ narrow */narrow: FixedArray<Int>
    /* @@ string */text: FixedArray<string>
    /* @@ enum */tags: FixedArray<Tag>
    /* @@ list */list: Array<int>
    /* @@ nested */nested: ValueArray<int>[]
    /* @@ mixed */mixed: FixedArray<string | Tag | undefined>
}

@interface Names {
    words: FixedArray<string | undefined>
}

@Names({words: /* @@ noWord */[undefined]})
class MissingWord {}

@Valid({counts: [1, 2], switches: [true, false], words: ["yes"], tags: [Tag.FIRST]})
class Complete {}

@Valid({counts: [1, 2], switches: [true, false], words: ["yes"], tags: /* @@ noTag */[undefined]})
class MissingTag {}

/* @@@ boxed Error Semantic error ESE0042: Type 'FixedArray<(Int|undefined)>' cannot be used for an annotation field. */
/* @@@ narrow Error Semantic error ESE0042: Type 'FixedArray<Int>' cannot be used for an annotation field. */
/* @@@ string Error Semantic error ESE0042: Type 'FixedArray<String>' cannot be used for an annotation field. */
/* @@@ enum Error Semantic error ESE0042: Type 'FixedArray<Tag>' cannot be used for an annotation field. */
/* @@@ list Error Semantic error ESE0042: Type 'Array<Int>' cannot be used for an annotation field. */
/* @@@ nested Error Semantic error ESE0042: Type 'FixedArray<ValueArray<Int>>' cannot be used for an annotation field. */
/* @@@ mixed Error Semantic error ESE0042: Type 'FixedArray<(String|Tag|undefined)>' cannot be used for an annotation field. */
/* @@@ noWord Error Syntax error ESY0027: This expression is not allowed as an annotation value. */
/* @@@ noTag Error Syntax error ESY0027: This expression is not allowed as an annotation value. */
