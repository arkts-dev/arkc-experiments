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

@Retention("SOURCE")
@interface MyAnno1 {
    testProperty1: string
    testProperty2: number
}

@MyAnno1({testProperty1: "123", testProperty2: 123})
@interface MyAnno2 {
    testProperty1: string
    testProperty2: number
}


/* @@? 22:2 Error Semantic error ESE0006: Only standard annotations can be applied to an annotation declaration. */