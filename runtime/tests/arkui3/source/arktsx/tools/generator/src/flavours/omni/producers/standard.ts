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
import { IDLReferenceType } from '@idlizer/core/idl';
import { SelectorBuilder, selectReference } from '../../../engine/selector';
import { terminate } from '@idlizer/kit';

const selector = SelectorBuilder.empty();

/// STANDARD LIBRARY (EDIT IT CAREFULLY)

const knownStandardTypes = new Set(['Error', 'KFloat32ArrayPtr', 'Partial']);

knownStandardTypes.forEach((typeName) => {
  selector.register<IDLReferenceType>({
    select: selectReference(typeName),
    makeDeclaration() {
      return { skip: true };
    },
    toNative() {
      terminate(
        `standardProducers: Standard library type "${typeName}" does not support native bridging (toNative/fromNative). These types are meant to be used only in ArkTS code and cannot be passed to native functions. Remove this type from native method signatures or provide custom native bridge implementations.`
      );
    },
    fromNative() {
      terminate(
        `standardProducers: Standard library type "${typeName}" does not support native bridging (toNative/fromNative). These types are meant to be used only in ArkTS code and cannot be passed to native functions. Remove this type from native method signatures or provide custom native bridge implementations.`
      );
    },
  });
});

export const standardProducers = selector;
