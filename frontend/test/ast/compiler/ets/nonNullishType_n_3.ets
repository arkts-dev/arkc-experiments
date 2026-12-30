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

type unionType = Object | null

function main(){
  let a: NonNullable unionType;
  a = null;
}


/* @@? 19:10 Error Semantic error ESE0223: Type 'NonNullable' requires exactly one type argument. */
/* @@? 19:22 Error Syntax error ESY0227: Unexpected token 'unionType'. */
/* @@? 19:22 Error Semantic error ESE0144: Type 'unionType' cannot be used here. */
