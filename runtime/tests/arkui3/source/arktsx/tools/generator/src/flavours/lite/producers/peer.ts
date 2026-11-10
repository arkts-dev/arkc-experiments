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

import { createReferenceType, getFQName, IDLInterface, isInterface } from '@idlizer/core/idl';
import { produceAlways, receiveAlways, selectDeclaration, SelectorBuilder } from '../../../engine/selector';
import { D, DD, E, FunctionDeclaration, Md, S, std, T, Ts, Vs } from '@idlizer/ost';
import { GO } from '../../../seed';

export const peerProducer = SelectorBuilder.single<IDLInterface>({
  select: selectDeclaration(isInterface),
  makeDeclaration(decl, library, selector) {
    const refName = getFQName(decl);

    const nativeModuleMethods: FunctionDeclaration[] = [];
    const peerMethods: FunctionDeclaration[] = [];
    const nativeMethods: FunctionDeclaration[] = [];

    decl.methods.forEach((method) => {
      const { managedBridgeFunction, nativeModuleSignature, nativeBridgeFunctions } = selector.interopBridges(
        method,
        library
      );

      peerMethods.push(managedBridgeFunction);
      nativeModuleMethods.push(nativeModuleSignature);
      nativeBridgeFunctions.forEach((func) => {
        nativeMethods.push(func);
      });
    });

    return {
      continuation: T.c(refName),
      declarations: [
        D.class(
          refName,
          [{ name: 'ptr', type: Ts.prim.pointer }],
          [
            DD({ modifiers: [Md.static()] }).func(
              'fromPtr',
              [{ name: 'ptr', type: Ts.prim.pointer }],
              T.c(refName),
              S.block([S.return(E.instance2(T.c(refName), [E.v('ptr')]))])
            ),
            D.func(
              std.names.members.ctor,
              [{ name: 'ptr', type: Ts.prim.pointer }],
              Ts.prim.void,
              S.block([S.e(E.bin('=', E.get(Vs.self, 'ptr'), E.v('ptr')))])
            ),
            ...peerMethods,
          ]
        ),
        D.class(library.config.nativeModule, [], nativeModuleMethods),
        ...nativeMethods,
      ],
    };
  },
  toNative(_, param) {
    return {
      arguments: [
        {
          expression: E.get(param, 'ptr'),
          type: Ts.prim.pointer,
        },
      ],
      receiver: receiveAlways(([arg]) => ({
        arguments: [
          {
            expression: arg,
            type: Ts.prim.pointer,
          },
        ],
      })),
    };
  },
  fromNative(decl, retVal) {
    return {
      expectedType: Ts.prim.pointer,
      returnExpression: E.call(E.get(E.type(GO.typeName(createReferenceType(decl))), 'fromPtr'), [retVal]),
      producer: produceAlways((cRetVal) => ({
        returnValue: cRetVal,
      })),
    };
  },
});
