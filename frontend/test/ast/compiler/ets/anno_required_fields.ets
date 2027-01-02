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

@interface AnnoSrc.ClassAuthor {
    mutilArray: number[][]
}

@ClassAuthor({mutilArray: /* @@ spread */[[...(()=>{})]]})
function main() {}

/* @@? 16:19 Error Syntax error ESY0230: Expected '{', got '.'. */
/* @@? 16:20 Error Syntax error ESY1111: Missing type annotation for 'ClassAuthor'. */
/* @@? 16:32 Error Syntax error ESY0224: Expected an identifier, got '{'. */
/* @@? 17:5 Error Semantic error ESE0042: Type 'FixedArray<Array<Double>>' cannot be used for an annotation field. */
/* @@@ spread Error Syntax error ESY0027: This expression is not allowed as an annotation value. */
/* @@? 20:2 Error Semantic error ESE0371: Cannot find type 'ClassAuthor'. */
