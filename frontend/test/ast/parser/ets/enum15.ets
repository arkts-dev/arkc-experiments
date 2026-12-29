/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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

enum InvalidInitTypeEnum {
  Red,
  Green = a2b,
  Blue
}




/* @@? 18:11 Error Semantic error ESE0143: Unresolved reference a2b */
/* @@? 19:3 Error Syntax error ESY133690: If an initializer for an enumeration member is not a constant expression, then all subsequent members must be explicitly initialized. */
