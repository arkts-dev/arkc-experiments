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

class A {}

function getProperty<K extends ((string)|number|A)>(key: K){}

function main():void{

  /* @@ label1 */type Key = "foo" | "field1";
  /* @@ label2 */type Value = Key|number|A;
  let x1:/* @@ label3 */Value = "foo2";
  let x2:/* @@ label4 */Value = "other field";

  getProperty</* @@ label5 */Key>("foo2")
  getProperty</* @@ label6 */Key>("other field")
}


/* @@@ label1 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@@ label2 Error Syntax error ESY0040: Type alias declarations are not allowed here. */
/* @@@ label3 Error Semantic error ESE0371: Cannot find type 'Value'. */
/* @@@ label4 Error Semantic error ESE0371: Cannot find type 'Value'. */
/* @@@ label5 Error Semantic error ESE0371: Cannot find type 'Key'. */
/* @@@ label6 Error Semantic error ESE0371: Cannot find type 'Key'. */
