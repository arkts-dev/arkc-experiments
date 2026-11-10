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

import {
  IDLType,
  forEachChild,
  isType,
  IDLMethod,
  IDLProperty,
  isMethod,
  isContainerType,
  IDLContainerUtils,
  isOptionalType,
  IDLBufferType,
  isReferenceType,
  isUnionType,
  IDLContainerType,
  IDLF32Type,
  IDLI8Type,
  IDLI16Type,
  IDLI32Type,
  IDLPointerType,
  IDLStringType,
  IDLU8Type,
  IDLU16Type,
  isEnum,
  isInterface,
} from '@idlizer/core/idl';
import { terminate } from '@idlizer/kit';
import { GeneratorLibrary } from '../library';

function satisfyTypePred(type: IDLType, predicate: (type: IDLType) => boolean): boolean {
  if (predicate(type)) {
    return true;
  }
  let found = false;
  forEachChild(type, (node) => {
    if (isType(node) && predicate(node)) {
      found = true;
    }
  });
  return found;
}

export function evalBlacklistMethodFilter(
  text: string,
  lib: GeneratorLibrary,
  methodOrProp: IDLMethod | IDLProperty
): boolean {
  if (!text.startsWith('$')) {
    terminate(`CAN NOT FILTER WITH OPTION "${text}"`);
  }
  const [command, ...values] = text.split(':');
  if (command === '$NAME') {
    return methodOrProp.name === values[0];
  }
  if (command === '$PARAM_IS') {
    const collectedTypes = isMethod(methodOrProp) ? methodOrProp.parameters.map((p) => p.type) : [methodOrProp.type];
    const types = collectedTypes.map((t) => lib.followTypedefs(t));
    switch (values[0]) {
      case 'generalSequence':
        return types.some((t) =>
          satisfyTypePred(
            t,
            (t) => isContainerType(t) && IDLContainerUtils.isSequence(t) && !isPrimitiveCollection(t, lib)
          )
        );
      case 'optional':
        return types.some((t) => satisfyTypePred(t, isOptionalType));
      case 'container':
        return types.some((t) => satisfyTypePred(t, isContainerType));
      case 'buffer':
        return types.some((t) => satisfyTypePred(t, (x) => x === IDLBufferType));
      case 'reference':
        return types.some((t) => satisfyTypePred(t, (x) => isReferenceType(x) && x.name === values[1]));
      case 'union':
        return types.some((t) => satisfyTypePred(t, isUnionType));
    }
    terminate(`UNKNOWN ARGUMENT "${values[0]}" to command "${command}"`);
  }
  if (command === '$RET_TYPE_IS') {
    const collectedType = isMethod(methodOrProp) ? methodOrProp.returnType : methodOrProp.type;
    const type = lib.followTypedefs(collectedType);
    switch (values[0]) {
      case 'generalSequence':
        return satisfyTypePred(
          type,
          (type) => isContainerType(type) && IDLContainerUtils.isSequence(type) && !isPrimitiveCollection(type, lib)
        );
      case 'optional':
        return satisfyTypePred(type, isOptionalType);
      case 'container':
        return satisfyTypePred(type, isContainerType);
      case 'buffer':
        return satisfyTypePred(type, (x) => x === IDLBufferType);
      case 'reference':
        return satisfyTypePred(type, (x) => isReferenceType(x) && x.name === values[1]);
      case 'union':
        return satisfyTypePred(type, isUnionType);
    }
    terminate(`UNKNOWN ARGUMENT "${values[0]}" to command "${command}"`);
  }
  terminate(`UNKNOWN PREDICATE "${command}"`);
}

export function findBlacklistRecord(ref: string, lib: GeneratorLibrary) {
  return (
    lib.config.declarations.custom.find((record) => record === ref) ??
    lib.config.declarations.ignore.find((record) => {
      if (typeof record === 'string') {
        return record === ref;
      }
      return record.name === ref;
    })
  );
}

export function isInterfaceWhitelisted(ref: string, lib: GeneratorLibrary): boolean {
  return !findBlacklistRecord(ref, lib);
}

export function isWhitelistedMember(ref: string, member: IDLMethod | IDLProperty, lib: GeneratorLibrary): boolean {
  const record = findBlacklistRecord(ref, lib);
  if (!record) {
    return true;
  }
  if (typeof record === 'string') {
    return true;
  }
  return !record.members.find((m) => member.name === m);
}

export function isPrimitiveCollection(type: IDLContainerType, lib: GeneratorLibrary): boolean {
  if (
    (
      [IDLI8Type, IDLU8Type, IDLI16Type, IDLU16Type, IDLI32Type, IDLF32Type, IDLStringType, IDLPointerType] as IDLType[]
    ).includes(type.elementType[0])
  ) {
    return true;
  }
  if (isReferenceType(type.elementType[0])) {
    const decl = lib.toDeclaration(type.elementType[0]);
    if (isInterface(decl)) {
      return true;
    }
    if (isEnum(decl)) {
      return true;
    }
  }
  return false;
}
