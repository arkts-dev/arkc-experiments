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
  IDLContainerType,
  isContainerType,
  IDLContainerUtils,
  isPrimitiveType,
  isReferenceType,
  isInterface,
  hasExtAttribute,
  IDLExtendedAttributes,
  isEnum,
  createReferenceType,
  IDLStringType,
} from '@idlizer/core/idl';
import { terminate } from '@idlizer/kit';
import { LWType, LWExpression, LWStatement, E, S, Ts, T } from '@idlizer/ost';
import { GO } from '../../../seed';
import { FromNativeDescription, SelectorBuilder, selectType, ToNativeDescription } from '../../../engine/selector';
import { TYPES, INTEROP_NAMES } from '../../../shared';
import { nativeAddress, useNativeDataClassBackend } from './common';
import { computeNativeLayout, makeStructureInfo } from '../../../inspect/dataLayout';
import { isPrimitiveCollection } from '../../../configuration/filter';

let sequenceTempIndex = 0;
const nextSequenceTemp = (prefix: string): string => `${prefix}${sequenceTempIndex++}`;

function makeToInteropCycle(
  bufName: string,
  idxName: string,
  bufType: LWType,
  param: LWExpression,
  castLength: (len: LWExpression) => LWExpression,
  length: LWExpression,
  bodyBuilder: (idxExpr: LWExpression) => LWStatement[]
): ToNativeDescription {
  const sourceLengthName = nextSequenceTemp('sourceLength');
  const sourceLengthExpr = E.v(sourceLengthName);
  const idxExpr = E.v(idxName);
  return {
    prepareStatements: [
      S.declaration(sourceLengthName, Ts.prim.i32, true, E.get(param, 'length')),
      S.declaration(bufName, bufType, true, E.instance2(bufType, [E.bin('+', length, E.c(1))])),
      S.e(E.bin('=', E.get(E.v(bufName), E.c(0)), castLength(sourceLengthExpr))),
      S.loop(
        E.bin('<', idxExpr, sourceLengthExpr),
        S.block(bodyBuilder(idxExpr)),
        S.declaration(idxName, Ts.prim.i32, true, E.c(0)),
        S.e(E.bin('+=', idxExpr, E.c(1)))
      ),
    ],
    arguments: [
      {
        expression: E.v(bufName),
        type: bufType,
      },
    ],
  };
}

/**
 * Like makeToInteropCycle but produces a KArray-compatible FixedArray:
 * no length-prefix slot, elements at indices 0..n-1.
 * The ANI layer extracts the length independently via FixedArray_GetLength,
 * so the count does not need to be embedded in the buffer.
 */
function makeToKArrayCycle(
  bufName: string,
  idxName: string,
  bufType: LWType,
  param: LWExpression,
  bodyBuilder: (idxExpr: LWExpression) => LWStatement[]
): ToNativeDescription {
  const idxExpr = E.v(idxName);
  return {
    prepareStatements: [
      S.declaration(bufName, bufType, true, E.instance2(bufType, [E.get(param, 'length')])),
      S.loop(
        E.bin('<', idxExpr, E.get(param, 'length')),
        S.block(bodyBuilder(idxExpr)),
        S.declaration(idxName, Ts.prim.i32, true, E.c(0)),
        S.e(E.bin('+=', idxExpr, E.c(1)))
      ),
    ],
    arguments: [
      {
        expression: E.v(bufName),
        type: bufType,
      },
    ],
  };
}

function makeFromKReturnArrayCycle(
  bufName: string,
  cntName: string,
  returnBufType: LWType,
  bufType: LWType,
  returnValue: LWExpression,
  bodyBuilder: (idxExpr: LWExpression) => [LWStatement[], LWExpression]
): FromNativeDescription {
  const cntExpr = E.v(cntName);
  const [loopBodyStatements, loopBodyExpression] = bodyBuilder(cntExpr);
  return {
    expectedType: returnBufType,
    returnExpression: E.v(bufName),
    afterNativeStatements: [
      S.declaration(bufName, bufType, true, E.instance2(bufType, [])),
      S.loop(
        E.bin('<', cntExpr, E.get(returnValue, 'length')),
        S.block([...loopBodyStatements, S.e(E.call(E.get(E.v(bufName), 'push'), [loopBodyExpression]))]),
        S.declaration(cntName, Ts.prim.i32, true, E.c(0)),
        S.e(E.bin('+=', cntExpr, E.c(1)))
      ),
    ],
  };
}

function makeFromInteropCycle(
  bufName: string,
  cntName: string,
  returnBufType: LWType,
  bufType: LWType,
  returnValue: LWExpression,
  factor: number,
  bodyBuilder: (idxExpr: LWExpression) => [LWStatement[], LWExpression],
  preLoopStatements: LWStatement[] = []
): FromNativeDescription {
  const bufNameLength = bufName + 'Length';
  const cntExpr = E.v(cntName);
  const idxExpr = factor === 1 ? E.bin('+', E.c(1), cntExpr) : E.bin('+', E.c(1), E.bin('*', cntExpr, E.c(factor)));
  const [loopBodyStatements, loopBodyExpression] = bodyBuilder(idxExpr);
  return {
    expectedType: returnBufType,
    returnExpression: E.v(bufName),
    afterNativeStatements: [
      S.declaration(bufName, bufType, true, E.instance2(bufType, [])),
      S.declaration(bufNameLength, Ts.prim.i32, true, E.call(E.get(E.get(returnValue, E.c(0)), 'toInt'), [])),
      ...preLoopStatements,
      S.loop(
        E.bin('<', cntExpr, E.v(bufNameLength)),
        S.block([...loopBodyStatements, S.e(E.call(E.get(E.v(bufName), 'push'), [loopBodyExpression]))]),
        S.declaration(cntName, Ts.prim.i32, true, E.c(0)),
        S.e(E.bin('+=', cntExpr, E.c(1)))
      ),
    ],
  };
}

export const containerProducer = SelectorBuilder.single<IDLContainerType>({
  select: selectType(isContainerType, IDLContainerUtils.isSequence, isPrimitiveCollection),
  makeDeclaration(type) {
    if (isPrimitiveType(type.elementType[0]) && type.elementType[0] !== IDLStringType) {
      return {
        continuation: Ts.vector(GO.typeName(type.elementType[0])),
        declarations: [],
      };
    }
    return {
      continuation: Ts.array(GO.typeName(type.elementType[0])),
      declarations: [],
    };
  },
  toNative(type, param, context) {
    const bufName = nextSequenceTemp('buffArray');
    const idxName = 'i';
    if (isPrimitiveType(type.elementType[0])) {
      return {
        arguments: [
          {
            expression: param,
            type: GO.typeName(type),
          },
        ],
      };
    }
    if (isReferenceType(type.elementType[0])) {
      const decl = context.lib.toDeclaration(type.elementType[0]);
      if (isInterface(decl)) {
        const isDataClass = hasExtAttribute(decl, IDLExtendedAttributes.DataClass);
        if (!isDataClass) {
          return makeToKArrayCycle(bufName, idxName, Ts.vector(T.c(TYPES.pointer)), param, (idxExpr) => [
            S.e(E.bin('=', E.get(E.v(bufName), idxExpr), E.get(E.get(param, idxExpr), 'ptr'))),
          ]);
        }

        if (useNativeDataClassBackend(context.lib)) {
          const nativeLayout = computeNativeLayout(decl, context.lib);
          const sourceLengthName = nextSequenceTemp('sourceLength');
          const arenaPtrName = nextSequenceTemp('arenaPtr');
          const arenaOwnerName = nextSequenceTemp('arenaOwner');
          const elementPtrName = nextSequenceTemp('elementPtr');
          const sourceLengthExpr = E.v(sourceLengthName);
          const arenaPtrExpr = E.v(arenaPtrName);
          const bufType = Ts.vector(T.c(TYPES.pointer));
          const idxExpr = E.v(idxName);
          return {
            prepareStatements: [
              S.declaration(sourceLengthName, Ts.prim.i32, true, E.get(param, 'length')),
              // Keep DataClass payload contiguous for better locality in native loops.
              S.declaration(
                arenaPtrName,
                T.c(TYPES.pointer),
                true,
                E.call(E.get(E.v(INTEROP_NAMES.InteropNativeModule), '_Malloc'), [
                  E.bin('*', sourceLengthExpr, E.c(nativeLayout.structureSize)),
                ])
              ),
              S.declaration(
                arenaOwnerName,
                T.c(TYPES.finalizable),
                true,
                E.instance2(T.c(TYPES.finalizable), [
                  arenaPtrExpr,
                  E.call(E.get(E.v(INTEROP_NAMES.InteropNativeModule), '_GetMallocFinalizer'), []),
                  E.c('true'),
                ])
              ),
              S.declaration(bufName, bufType, true, E.instance2(bufType, [sourceLengthExpr])),
              S.loop(
                E.bin('<', idxExpr, sourceLengthExpr),
                S.block([
                  S.declaration(
                    elementPtrName,
                    T.c(TYPES.pointer),
                    true,
                    nativeAddress(arenaPtrExpr, E.bin('*', idxExpr, E.c(nativeLayout.structureSize)))
                  ),
                  S.e(E.call(E.get(E.get(param, idxExpr), 'cloneTo'), [E.v(elementPtrName), E.c(0)])),
                  S.e(E.bin('=', E.get(E.v(bufName), idxExpr), E.v(elementPtrName))),
                ]),
                S.declaration(idxName, Ts.prim.i32, true, E.c(0)),
                S.e(E.bin('+=', idxExpr, E.c(1)))
              ),
              // Touch owner so the variable is observed and retained past the loop.
              S.e(E.get(E.v(arenaOwnerName), 'ptr')),
            ],
            arguments: [
              {
                expression: E.v(bufName),
                type: bufType,
              },
            ],
          };
        }

        const dataClassStat = makeStructureInfo(decl, context.lib);
        const bufSize = dataClassStat.structureSize;
        return makeToInteropCycle(
          bufName,
          idxName,
          dataClassStat.bufferType,
          param,
          (len) =>
            dataClassStat.basedOn === 'Int32' ? E.call(E.get(len, 'toInt'), []) : E.call(E.get(len, 'toFloat'), []),
          E.bin('*', E.c(bufSize), E.get(param, 'length')),
          (idxExpr) => [
            S.e(
              E.call(E.get(E.get(param, idxExpr), 'cloneTo'), [
                E.v(bufName),
                E.bin('+', E.c(1), E.bin('*', E.c(bufSize), idxExpr)),
              ])
            ),
          ]
        );
      }
      if (isEnum(decl)) {
        const bufType = Ts.vector(Ts.prim.i32);
        return makeToInteropCycle(
          bufName,
          idxName,
          bufType,
          param,
          (len) => E.call(E.get(len, 'toInt'), []),
          E.bin('+', E.c(1), E.get(param, 'length')),
          (idxExpr) => [
            S.e(
              E.bin(
                '=',
                E.get(E.v(bufName), E.bin('+', idxExpr, E.c(1))),
                E.call(E.get(E.get(param, idxExpr), 'valueOf'), [])
              )
            ),
          ]
        );
      }
    }
    terminate(
      `containerProducer.toNative(): Cannot generate native bridge for container type "${DebugUtils.debugPrintType(type)}". The element type is not synchronized. Supported element types: primitives, DataClass interfaces, peer interfaces, and enums.`
    );
  },
  fromNative(type, returnValue, context) {
    const bufName = nextSequenceTemp('returnBufferArray');
    const cntName = 'i';
    if (isPrimitiveType(type.elementType[0])) {
      return {
        expectedType: GO.typeName(type),
        returnExpression: returnValue,
      };
    }
    if (isReferenceType(type.elementType[0])) {
      const decl = context.lib.toDeclaration(type.elementType[0]);
      if (isInterface(decl)) {
        const isDataClass = hasExtAttribute(decl, IDLExtendedAttributes.DataClass);
        if (!isDataClass) {
          return makeFromInteropCycle(
            bufName,
            cntName,
            Ts.vector(T.c(TYPES.pointer)),
            Ts.array(GO.typeName(createReferenceType(decl))),
            returnValue,
            1,
            (idxExpr) => [
              [],
              E.instance2(GO.typeName(createReferenceType(decl)), [E.get(returnValue, idxExpr), E.c('true')]),
            ]
          );
        }

        if (useNativeDataClassBackend(context.lib)) {
          return makeFromKReturnArrayCycle(
            bufName,
            cntName,
            Ts.vector(T.c(TYPES.pointer)),
            Ts.array(GO.typeName(createReferenceType(decl))),
            returnValue,
            (idxExpr) => [
              [],
              E.instance2(GO.typeName(createReferenceType(decl)), [E.get(returnValue, idxExpr), E.c(0), E.c('true')]),
            ]
          );
        }

        const dataClassStat = makeStructureInfo(decl, context.lib);
        const bufSize = dataClassStat.structureSize;
        return makeFromInteropCycle(
          bufName,
          cntName,
          dataClassStat.bufferType,
          Ts.array(GO.typeName(createReferenceType(decl))),
          returnValue,
          bufSize,
          (idxExpr) => [[], E.instance2(GO.typeName(createReferenceType(decl)), [returnValue, idxExpr])]
        );
      }
      if (isEnum(decl)) {
        return makeFromInteropCycle(
          bufName,
          cntName,
          Ts.vector(Ts.prim.i32),
          Ts.array(GO.typeName(createReferenceType(decl))),
          returnValue,
          1,
          (idxExpr) => [
            [],
            E.call(E.get(E.type(GO.typeName(createReferenceType(decl))), 'fromValue'), [E.get(returnValue, idxExpr)]),
          ]
        );
      }
    }
    terminate(
      `containerProducer.fromNative(): Cannot generate native bridge for container type "${DebugUtils.debugPrintType(type)}". The element type is not synchronized. Supported element types: primitives, DataClass interfaces, peer interfaces, and enums.`
    );
  },
});
