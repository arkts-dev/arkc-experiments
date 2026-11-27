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

interface First {}
interface Second extends First {}
class Other implements First {}
class Token implements Second {}
interface I<T extends First> { read(value: T): int }
interface J<T extends Second> { read(value: T): int }
class /* @@ collision */Reader implements I<Other>, J<Token> {
    read(value: Other): int { return 11; }
    read(value: Token): int { return 22; }
}

/* @@@ collision Error Semantic error ESE293851: Bridge for member 'read' conflicts with a member of 'J<Token>'. */
