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

console.log(`${tag} resultcom:end`);
console.info(`${tag} resultcom:end`);
console.debug(`${tag} resultcom:end`);
console.warn(`${tag} resultcom:end`);
console.error(`${tag} resultcom:end`);
console.log(`resultcom:end`, tag);
console.log(tag, `resultcom:end`);
console.log(tag + `resultcom:end`);
console.log(`resultcom:end` + tag);
console.log('resultcom:end' + tag);
console.log("resultcom:end" + tag);

/* @@? 16:16 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
/* @@? 17:17 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
/* @@? 18:18 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
/* @@? 19:17 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
/* @@? 20:18 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
/* @@? 21:30 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
/* @@? 22:13 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
/* @@? 23:13 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
/* @@? 24:31 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
/* @@? 25:31 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
/* @@? 26:31 Error Semantic error ESE0143: Cannot resolve name 'tag'. */
