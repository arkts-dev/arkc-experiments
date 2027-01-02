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
    authorName: string
    authorAge: /* @@ age */int
    testBool: /* @@ bool */string
    favorColor: Color
    color: FixedArray<Color | undefined>
    reviewers: FixedArray<string | undefined>
    reviewersAge: /* @@ ages */int[]
    testBools: ValueArray<boolean>
    values: number[]
}

/* @@@ age Error Semantic error ESE0038: Field 'authorAge' has a different type in the declaration of annotation 'ClassAuthor'. */
/* @@@ bool Error Semantic error ESE0038: Field 'testBool' has a different type in the declaration of annotation 'ClassAuthor'. */
/* @@@ ages Error Semantic error ESE0038: Field 'reviewersAge' has a different type in the declaration of annotation 'ClassAuthor'. */
