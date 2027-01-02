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

enum Color { GREEN, RED, BLUE }
enum Size { S, M, L, XL, XXL }

@interface MyAnno {
    testProperty1: string
    testProperty2: boolean
    testProperty3: ValueArray<int>
    testProperty4: Color
    testProperty5: FixedArray<Size | undefined>
}

@MyAnno({
    testProperty1: /* @@ text */1,
    testProperty2: /* @@ flag */"false",
    testProperty3: [/* @@ one */1.1, /* @@ pi */3.14],
    testProperty4: /* @@ color */Size.L,
    testProperty5: [/* @@ green */Color.GREEN, /* @@ blue */Color.BLUE]
})
class Target {}

/* @@@ text Error Semantic error ESE0318: Type 'Int' is not assignable to type 'String'. */
/* @@@ flag Error Semantic error ESE0318: Type 'String' is not assignable to type 'Boolean'. */
/* @@@ one Error Semantic error ESE0227: Array element at index 0 has type 'Double'. Expected 'Int'. */
/* @@@ pi Error Semantic error ESE0227: Array element at index 1 has type 'Double'. Expected 'Int'. */
/* @@@ color Error Semantic error ESE0318: Type 'Size' is not assignable to type 'Color'. */
/* @@@ green Error Semantic error ESE0227: Array element at index 0 has type 'Color'. Expected 'Size|undefined'. */
/* @@@ blue Error Semantic error ESE0227: Array element at index 1 has type 'Color'. Expected 'Size|undefined'. */
