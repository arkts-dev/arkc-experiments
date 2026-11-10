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
  IDLOptionalType,
  isOptionalType,
  isReferenceType,
  isInterface,
  hasExtAttribute,
  IDLExtendedAttributes,
  IDLStringType,
} from '@idlizer/core/idl';
import { Ts, E, Hs, T, LWKind, std, LWStatement, S, Vs } from '@idlizer/ost';
import { GO } from '../../../seed';
import { SelectorBuilder, selectType } from '../../../engine/selector';
import { OUT_TYPE_NAME, TYPES } from '../../../shared';
import { DATA_CLASS_INTEROP_METHOD, useNativeDataClassBackend } from './common';
import { makeStructureInfo } from '../../../inspect/dataLayout';
import { force } from '../../../utils';

export const optionalProducer = SelectorBuilder.single<IDLOptionalType>({
  select: selectType(isOptionalType),
  makeDeclaration(type) {
    return {
      continuation: Ts.union([GO.typeName(type.type), Ts.prim.undefined]),
      declarations: [],
    };
  },
  toNative(type, param, context) {
    if (isReferenceType(type.type)) {
      if (type.type.name === OUT_TYPE_NAME) {
        return {
          arguments: [
            {
              expression: E.call(E.get(param, 'toBuffer', [Hs.questionMark()]), []),
              type: Ts.union([Ts.vector(GO.typeName(force(type.type.typeArguments)[0])), Ts.prim.undefined]),
            },
          ],
        };
      }
      const decl = context.lib.toDeclaration(type.type);
      if (isInterface(decl)) {
        if (!hasExtAttribute(decl, IDLExtendedAttributes.DataClass)) {
          return {
            arguments: [
              {
                expression: E.bin('??', E.get(param, 'ptr', [Hs.questionMark()]), E.c('0')),
                type: T.c(TYPES.pointer),
              },
            ],
          };
        }
        if (useNativeDataClassBackend(context.lib)) {
          return {
            arguments: [
              {
                expression: E.bin('??', E.get(param, 'ptr', [Hs.questionMark()]), E.c(0)),
                type: T.c(TYPES.pointer),
              },
            ],
          };
        }
        const dataInfo = makeStructureInfo(decl, context.lib);
        return {
          arguments: [
            {
              expression: E.call(E.get(param, DATA_CLASS_INTEROP_METHOD, [Hs.questionMark()]), []),
              type: Ts.union([dataInfo.bufferType, Ts.prim.undefined]),
            },
          ],
        };
      }
    }
    return {
      arguments: [
        {
          expression: param,
          type: GO.typeName(type),
        },
      ],
    };
  },
  fromNative(type, returnValue, context) {
    const { expectedType, returnExpression, afterNativeStatements, beforeNativeStatements, extendCallArguments } =
      context.selector.fromNative(type.type, returnValue, context);
    // already use out parameter
    if (expectedType.kind === LWKind.ValueType && expectedType.name === std.names.types.void) {
      const stmts: LWStatement[] = [S.if(E.unary('!', returnValue), S.block([S.return(Vs.undef)]))];
      return {
        expectedType: Ts.prim.boolean,
        returnExpression: returnExpression,
        beforeNativeStatements: beforeNativeStatements,
        afterNativeStatements: stmts.concat(afterNativeStatements ?? []),
        extendCallArguments,
      };
    }
    // special case
    if (type.type === IDLStringType) {
      return {
        expectedType: GO.typeName(type),
        returnExpression,
        afterNativeStatements,
        beforeNativeStatements,
        extendCallArguments,
      };
    }
    // use pointer -> peer class
    if (expectedType.kind === LWKind.ValueType && expectedType.name === TYPES.pointer) {
      const stmts: LWStatement[] = [S.if(E.bin('==', returnValue, E.c('0')), S.block([S.return(Vs.undef)]))];
      return {
        expectedType,
        returnExpression,
        beforeNativeStatements,
        afterNativeStatements: stmts.concat(afterNativeStatements ?? []),
        extendCallArguments,
      };
    }
    // make out parameter
    const retValBufferName = 'returnValueBuf';
    const prepareStatement = S.declaration(
      retValBufferName,
      Ts.vector(expectedType),
      true,
      E.instance2(Ts.vector(expectedType), [E.c(1)])
    );
    const undefReturnStatement: LWStatement[] = [S.if(E.unary('!', returnValue), S.block([S.return(Vs.undef)]))];
    return {
      expectedType: Ts.prim.boolean,
      returnExpression: E.get(E.v(retValBufferName), E.c(0)),
      beforeNativeStatements: (beforeNativeStatements ?? []).concat(prepareStatement),
      afterNativeStatements: undefReturnStatement.concat(afterNativeStatements ?? []),
      extendCallArguments: [
        {
          name: retValBufferName,
          expression: E.v('returnValueBuf'),
          type: Ts.vector(expectedType),
        },
      ],
    };
  },
});
