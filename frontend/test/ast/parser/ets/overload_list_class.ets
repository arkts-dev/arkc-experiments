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

class Reader {
    readNumber(x: int): int { return x; }
    overload read { readNumber }
}

/* @@? 18:13 Error Syntax error ESY0121: Field type annotation expected. */
/* @@? 18:18 Error Syntax error ESY0121: Field type annotation expected. */
/* @@? 18:19 Error Syntax error ESY0227: Unexpected token '{'. */
/* @@? 18:21 Error Semantic error ESE0351: Variable 'readNumber' has already been declared. */
/* @@? 18:31 Error Syntax error ESY0121: Field type annotation expected. */
/* @@? 19:1 Error Syntax error ESY0227: Unexpected token '}'. */
