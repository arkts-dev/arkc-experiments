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

class Token {}
class Parent { final read(value: Token): int { return 11; } }
interface Entry<T extends Object> { read(value: T): int }
class /* @@ collision */Child extends Parent implements Entry<Token> {}

// The inherited body satisfies the source contract, but its adapter would
// override the final read(Token) under the runtime's parameter variance.
/* @@@ collision Error Semantic error ESE293851: Bridge for member 'read' conflicts with a member of 'Parent'. */
