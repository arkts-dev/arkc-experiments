/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

/**
 * The pandasm record name of a class that is loaded right now.
 *
 * A generated program names its callees as `<record>.<method>`, and a record
 * name is a module path — which is a thing source code should not have to
 * restate by hand, and cannot be trusted to get right. Asking the VM turns
 * "what is this symbol called?" into a fact rather than a convention: the
 * descriptor is `Larktsx/foo/bar/Baz;` and the record is `arktsx.foo.bar.Baz`.
 */
import { Type } from "arkruntime";

export function recordNameOfClass(cls: Type): string {
    const descriptor = cls.getDescriptor()
    const body = descriptor.substring(1, descriptor.length - 1)
    return body.replaceAll("/", ".")
}
