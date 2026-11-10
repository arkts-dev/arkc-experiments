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

import { IDLInterface, isInterface, getExtAttribute, IDLExtendedAttributes, getFQName } from '@idlizer/core/idl';
import { terminate } from '@idlizer/kit';
import { T, D, std, Ts, S, E, Vs, LWStatement } from '@idlizer/ost';
import { GO } from '../../../seed';
import { selectDeclaration, SelectorBuilder, ToNativeDescription } from '../../../engine/selector';

export const classSpreadProducer = SelectorBuilder.single<IDLInterface>({
  select: selectDeclaration(isInterface, (x) => getExtAttribute(x, IDLExtendedAttributes.DataClass) === 'Spread'),
  makeDeclaration(decl) {
    const name = getFQName(decl);
    return {
      continuation: T.c(name),
      declarations: [
        D.class(
          name,
          decl.properties.map((prop) => ({
            name: prop.name,
            type: GO.typeName(prop.type),
          })),
          [
            D.func(
              std.names.members.ctor,
              decl.properties.map((prop) => ({
                name: prop.name,
                type: GO.typeName(prop.type),
              })),
              Ts.prim.void,
              S.block(decl.properties.map((prop) => S.e(E.bin('=', E.get(Vs.self, prop.name), E.v(prop.name)))))
            ),
          ]
        ),
      ],
    };
  },
  toNative(decl, param, context) {
    const params: ToNativeDescription['arguments'] = [];
    const stmts: LWStatement[] = [];
    decl.properties.forEach((prop) => {
      const { arguments: args, prepareStatements } = context.selector.toNative(
        prop.type,
        E.get(param, prop.name),
        context
      );
      args.forEach((arg) => {
        params.push(arg);
      });
      stmts.push(...(prepareStatements ?? []));
    });
    return {
      prepareStatements: stmts,
      arguments: params,
    };
  },
  fromNative() {
    terminate(
      'classSpreadProducer: Spread DataClass ([DataClass("Spread")]) cannot be returned from native functions. Spread mode only supports passing ArkTS objects TO native code, not receiving them FROM native code. Use standard DataClass mode or Peer interface instead.'
    );
  },
});
