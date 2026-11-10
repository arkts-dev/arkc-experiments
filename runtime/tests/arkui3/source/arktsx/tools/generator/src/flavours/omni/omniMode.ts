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

import { Selector, SelectorBuilder } from '../../engine/selector';
import { nativeNameCApi } from './backend/capi';
import { nativeNameAndroid } from './backend/jni';
import { classDataProducer } from './producers/classData';
import { classPeerProducer } from './producers/classPeer';
import { classSpreadProducer } from './producers/classSpread';
import { containerProducer } from './producers/container';
import { enumProducer } from './producers/enum';
import { optionalProducer } from './producers/optional';
import { outProducer } from './producers/out';
import { primitiveProducers } from './producers/primitive';
import { standardProducers } from './producers/standard';

enum KnownBackends {
  ANDROID = 'android',
  SKIA = 'skia',
}

function nativeCallGenerator(tag: string) {
  switch (tag) {
    case KnownBackends.ANDROID:
      return nativeNameAndroid;
    case KnownBackends.SKIA:
      return nativeNameCApi;
  }
  return undefined;
}

export function createOmniSelectors(): Selector {
  return SelectorBuilder.empty()
    .add(primitiveProducers)
    .add(outProducer)
    .add(standardProducers)
    .add(optionalProducer)
    .add(containerProducer)
    .add(enumProducer)
    .add(classSpreadProducer)
    .add(classDataProducer)
    .add(classPeerProducer)
    .build({ nativeCallGenerator });
}
