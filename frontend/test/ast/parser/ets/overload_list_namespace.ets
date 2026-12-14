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

namespace Readers {
    function readNumber(x: int): int { return x; }
    overload read { readNumber }
}

/* @@? 18:5 Error Semantic error ESE0143: Unresolved reference overload */
/* @@? 18:14 Error Syntax error ESY0227: Unexpected token 'read'. */
/* @@? 18:14 Error Semantic error ESE0143: Unresolved reference read */
/* @@? 18:19 Error Syntax error ESY0227: Unexpected token '{'. */
