/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
 
enum Color { Red, Green, Blue }

enum ColorB {
    Red = Color.Red,
    Green = /* @@ label */"Green"
}
enum ColorC {
    Red = Color.Red,
    Green = /* @@ label1 */ColorB.Green
}


/* @@? 19:11 Error Semantic error ESE0127: No matching construct signature for enum31.ColorB(Int, Color, String) */
/* @@? 19:11 Error Semantic error ESE0046: Type 'Color' is not compatible with type 'String' at index 2 */
/* @@? 23:11 Error Semantic error ESE0342: Type of enumeration constants must be any integer or string type or explicitly defined and they must be of the same type. */
