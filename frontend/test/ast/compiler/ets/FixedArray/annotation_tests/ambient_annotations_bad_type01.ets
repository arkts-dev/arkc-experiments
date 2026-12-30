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

import {ClassAuthor, Color} from "./annotation_src"

@interface ClassAuthor {
    authorName: string = "Jim"
    /* @@ label */authorAge: /* @@ label1 */int = /* @@ label2 */32
    /* @@ label3 */testBool: /* @@ label4 */string = "false"
    /* @@ label5 */favorColor: Color
    /* @@ label6 */color: FixedArray<Color | undefined>
    reviewers: FixedArray<string | undefined> = ["Bob", "Jim", "Tom"]
    reviewersAge: /* @@ label7 */int[] = [18, 21, 32]
    testBools: ValueArray<boolean> = [false, true, false]
    values: number[] = [1, 2, 3, 4, +5, 6, 7, 8, -9]
}

/* @@@ label Error Semantic error ESE0039: The initializer for field 'authorAge' differs from the one declared in annotation 'ClassAuthor'. */
/* @@@ label1 Error Semantic error ESE0038: Field 'authorAge' has a different type in the declaration of annotation 'ClassAuthor'. */
/* @@@ label2 Error Semantic error ESE0036: The annotation initializer differs from its declared value. */
/* @@@ label3 Error Semantic error ESE0039: The initializer for field 'testBool' differs from the one declared in annotation 'ClassAuthor'. */
/* @@@ label4 Error Semantic error ESE0038: Field 'testBool' has a different type in the declaration of annotation 'ClassAuthor'. */
/* @@@ label5 Error Semantic error ESE0039: The initializer for field 'favorColor' differs from the one declared in annotation 'ClassAuthor'. */
/* @@@ label6 Error Semantic error ESE0039: The initializer for field 'color' differs from the one declared in annotation 'ClassAuthor'. */
/* @@@ label7 Error Semantic error ESE0038: Field 'reviewersAge' has a different type in the declaration of annotation 'ClassAuthor'. */
