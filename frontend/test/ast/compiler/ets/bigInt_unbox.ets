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

function checker(id_main: int) {
  return (id_main != id_current) ? 0 : 1n's{
}

/* @@? 17:22 Error Semantic error ESE0143: Cannot resolve name 'id_current'. */
/* @@? 17:42 Error Syntax error ESY0265: A string literal cannot contain an unescaped line break. */
/* @@? 17:42 Error Syntax error ESY0227: Unexpected token 's{'. */
