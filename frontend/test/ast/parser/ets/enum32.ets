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
 
enum Color { Red = /* @@ label */Color4.Red }
enum Color2 { Red = /* @@ label1 */Color.Red }
enum Color3 { Red = /* @@ label2 */Color2.Red }
enum Color4 { Red = /* @@ label3 */Color3.Red }


/* @@@ label Error Semantic error ESE211578: Cannot infer the enum type. Specify a base type or provide a constant integer or string initializer. */
/* @@@ label1 Error Semantic error ESE211578: Cannot infer the enum type. Specify a base type or provide a constant integer or string initializer. */
/* @@@ label2 Error Semantic error ESE211578: Cannot infer the enum type. Specify a base type or provide a constant integer or string initializer. */
/* @@@ label3 Error Semantic error ESE211578: Cannot infer the enum type. Specify a base type or provide a constant integer or string initializer. */
