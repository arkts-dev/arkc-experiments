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

function main(): void {
    /* @@ runtime */Runtime.getHashCode(new Object());
    /* @@ debug */CoroutineExtras.isMainWorker();
    /* @@ memory */memory.getStringSizeInBytes("abc");
    /* @@ reflect */reflect.isLiteralInitializedInterface(new Object());
    /* @@ internalBox */__es2panda_internal__arkruntime_import_alias_Box;
    /* @@ internalStub */__es2panda_internal__arkruntime_import_alias_stub;
    /* @@ internalAnnotation */__es2panda_internal__arkruntime_import_alias_annotation;
}

/* @@@ runtime Error Semantic error ESE0143: Cannot resolve name 'Runtime'. */
/* @@@ debug Error Semantic error ESE0143: Cannot resolve name 'CoroutineExtras'. */
/* @@@ memory Error Semantic error ESE0143: Cannot resolve name 'memory'. */
/* @@@ reflect Error Semantic error ESE0143: Cannot resolve name 'reflect'. */
/* @@@ internalBox Error Semantic error ESE0143: Cannot resolve name '__es2panda_internal__arkruntime_import_alias_Box'. */
/* @@@ internalStub Error Semantic error ESE0143: Cannot resolve name '__es2panda_internal__arkruntime_import_alias_stub'. */
/* @@@ internalAnnotation Error Semantic error ESE0143: Cannot resolve name '__es2panda_internal__arkruntime_import_alias_annotation'. */
