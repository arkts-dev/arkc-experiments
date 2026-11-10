/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

import { capitalize } from '@idlizer/core';
import { getNamespacesPathFor, getPackageClause, IDLInterface, IDLMethod, isInterface } from '@idlizer/core/idl';

const NM_METHOD_PREFIX = '_';

export function guessNativeModuleFunctionByParent(parent: IDLInterface): string {
  const methodName: string[] = [];
  const parentPackage = getPackageClause(parent).slice();
  parentPackage.pop(); // this is the file name
  methodName.push(...parentPackage);
  const parentsNamespaces = getNamespacesPathFor(parent);
  parentsNamespaces.forEach((ns) => {
    methodName.push(ns.name);
  });
  methodName.push(parent.name);
  return methodName.reduce((a, s) => a + s + '_', NM_METHOD_PREFIX);
}

export function guessNativeModuleFunctionName(method: IDLMethod) {
  let methodName = '';
  if (method.parent && isInterface(method.parent)) {
    methodName += guessNativeModuleFunctionByParent(method.parent);
  }
  methodName += capitalize(method.name);
  return methodName;
}
