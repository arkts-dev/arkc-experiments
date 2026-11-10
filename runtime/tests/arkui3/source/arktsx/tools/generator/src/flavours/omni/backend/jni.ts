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
  DebugUtils,
  getFQName,
  IDLBooleanType,
  IDLF32Type,
  IDLF64Type,
  IDLI16Type,
  IDLI32Type,
  IDLI64Type,
  IDLI8Type,
  IDLMethod,
  IDLPointerType,
  IDLThisType,
  IDLType,
  IDLU16Type,
  IDLU32Type,
  IDLU64Type,
  IDLU8Type,
  IDLVoidType,
  isPrimitiveType,
  isReferenceType,
} from '@idlizer/core/idl';
import { E, Hint, Hs, LWExpression, LWKind, LWType, std, T } from '@idlizer/ost';
import { terminate } from '@idlizer/kit';
import { NATIVE_TYPES } from '../../../shared';
import { force } from '../../../utils';

function fqToJavaName(fqNameRow: string): string {
  const fqName = fqNameRow.split('.');
  const baseName = force(fqName.pop());
  const fileName = fqName.pop();
  //remove filename when it is the same with interface name
  if (fileName && baseName !== fileName) {
    fqName.push(fileName);
  }
  fqName.push(baseName);
  return fqName.join('/');
}

function toJNIType(type: LWType): [LWType, Hint[]] {
  if (type.kind !== LWKind.ValueType) {
    terminate(
      `toJNIType(): Expected ValueType, got kind "${type.kind}". JNI type conversion only supports value types. Check that the type is a primitive, void, or object type.`
    );
  }
  switch (type.name) {
    case NATIVE_TYPES.i8:
      return [T.c('jbyte'), [Hs.staticMethod()]];
    case NATIVE_TYPES.u8:
      return [T.c('jbyte'), [Hs.staticMethod()]];
    case NATIVE_TYPES.i16:
      return [T.c('jshort'), [Hs.staticMethod()]];
    case NATIVE_TYPES.u16:
      return [T.c('jshort'), [Hs.staticMethod()]];
    case NATIVE_TYPES.i32:
      return [T.c('jint'), [Hs.staticMethod()]];
    case NATIVE_TYPES.u32:
      return [T.c('jint'), [Hs.staticMethod()]];
    case NATIVE_TYPES.i64:
      return [T.c('jlong'), [Hs.staticMethod()]];
    case NATIVE_TYPES.u64:
      return [T.c('jlong'), [Hs.staticMethod()]];
    case NATIVE_TYPES.f32:
      return [T.c('jfloat'), [Hs.staticMethod()]];
    case NATIVE_TYPES.f64:
      return [T.c('jdouble'), [Hs.staticMethod()]];
    case NATIVE_TYPES.boolean:
      return [T.c('jboolean'), [Hs.staticMethod()]];
    case NATIVE_TYPES.string:
      return [T.c('jobject'), []];
    case NATIVE_TYPES.object:
      return [T.c('jobject'), []];
    case NATIVE_TYPES.nativePointer:
      return [T.c('jobject'), []];
    case NATIVE_TYPES.void:
      return [T.c('void'), []];
    case std.names.types.void:
      return [T.c('void'), []];
  }
  terminate(
    `toJNIType(): Cannot map type "${type.name}" to JNI type. This type is not supported in JNI native method generation. Supported types: i8, u8, i16, u16, i32, u32, i64, u64, f32, f64, boolean, string, object, nativePointer, and void.`
  );
}

function toJNISigType(type: IDLType): string {
  if (isPrimitiveType(type)) {
    switch (type) {
      case IDLBooleanType:
        return 'Z';
      case IDLI8Type:
      case IDLU8Type:
        return 'B';
      case IDLI16Type:
      case IDLU16Type:
        return 'S';
      case IDLI32Type:
      case IDLU32Type:
        return 'I';
      case IDLI64Type:
      case IDLU64Type:
        return 'J';
      case IDLF32Type:
        return 'F';
      case IDLF64Type:
        return 'D';
      case IDLVoidType:
        return 'V';
      case IDLPointerType:
        return 'J';
    }
  }
  if (isReferenceType(type)) {
    return `L${fqToJavaName(type.name)};`;
  }
  terminate(
    `toJNISigType(): Cannot convert type "${DebugUtils.debugPrintType(type)}" to JNI signature type. This type is not supported in JNI native method generation. Supported types: primitives, void, pointer, and reference types (interfaces).`
  );
}

// Assuming the idl method is perfectly match java
function toJNISignature(method: IDLMethod): string {
  let result = '';
  result += '(';
  method.parameters.forEach((param) => {
    result += toJNISigType(param.type);
  });
  result += ')';
  result += toJNISigType(method.returnType);
  return result;
}

export function nativeNameAndroid(method: IDLMethod, args: [LWExpression, LWType][], returnType: LWType): LWExpression {
  const callArgs: LWExpression[] = [];
  if (method.parent) {
    callArgs.push(E.s(fqToJavaName(getFQName(method.parent))));
  }
  callArgs.push(E.s(method.name));
  callArgs.push(E.s(toJNISignature(method)));
  callArgs.push(
    ...args.map((a) => {
      const [castedType, hints] = toJNIType(a[1]);
      return E.cast(a[0], castedType, hints);
    })
  );
  const types = args.map((a) => toJNIType(a[1])[0]);
  if (!method.isStatic) {
    types.shift(); // first type is self by contract
  }
  const [jniReturnType, jniReturnHint] = toJNIType(returnType);
  if (method.returnType === IDLVoidType || method.returnType === IDLThisType) {
    types.unshift(T.c('void'));
  } else {
    types.unshift(jniReturnType);
  }
  const theCall = E.call(
    E.get(E.type(T.c('JniCaller', ...types)), method.isStatic ? 'invokeStatic' : 'invoke'),
    callArgs
  );
  if (method.returnType === IDLVoidType || method.returnType === IDLThisType) {
    return theCall;
  }
  return E.cast(theCall, returnType, jniReturnHint);
}
