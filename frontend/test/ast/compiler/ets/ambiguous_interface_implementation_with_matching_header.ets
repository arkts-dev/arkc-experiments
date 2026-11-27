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
interface Entry<T extends Object> { read(value: T): int }
class /* @@ implementation */Reader implements Entry<Token> {
    read(value: Token): int { return 1; }
    read(value: Object): int { return 2; }
}

/* @@@ implementation Error Semantic error ESE293852: Ambiguous implementation of member 'read' in 'Reader'. */
