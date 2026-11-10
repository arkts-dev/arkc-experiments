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

import { IDLEnum, isEnum, getFQName, createReferenceType } from '@idlizer/core/idl';
import { T, D, E } from '@idlizer/ost';
import { GO } from '../../../seed';
import { selectDeclaration, SelectorBuilder } from '../../../engine/selector';
import { TYPES } from '../../../shared';

export const enumProducer = SelectorBuilder.single<IDLEnum>({
  select: selectDeclaration(isEnum),
  makeDeclaration(decl, lib) {
    lib.tracker.track(decl);
    const name = getFQName(decl);
    return {
      continuation: T.c(name),
      declarations: [
        D.enum(
          name,
          decl.elements.map((e) => ({
            name: e.name,
            value: e.initializer,
          }))
        ),
      ],
    };
  },
  toNative(_, param) {
    return {
      arguments: [
        {
          expression: E.call(E.get(param, 'valueOf'), []),
          type: T.c(TYPES.i32),
        },
      ],
    };
  },
  fromNative(decl, returnValue) {
    return {
      expectedType: T.c(TYPES.i32),
      returnExpression: E.call(E.get(E.type(GO.typeName(createReferenceType(decl))), 'fromValue'), [returnValue]),
    };
  },
});
