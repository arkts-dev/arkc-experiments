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

import { dirname, resolve } from 'node:path';
import { ProjectConfig, ProjectUserConfig } from './schema';
import { capitalize } from '@idlizer/core';

export const CONFIG_SEARCH_PATHS = ['.idlizer.config.json', '.idlizerrc', '.idlizerrc.json'];

export function resolveConfigPaths(userConfig: ProjectUserConfig, foundPath: string): ProjectConfig {
  foundPath = dirname(foundPath);
  if (userConfig.generated.nativeOutput) {
    userConfig.generated.nativeOutput = resolve(foundPath, userConfig.generated.nativeOutput);
  }
  userConfig.generated.native.forEach((record) => {
    record.output = resolve(foundPath, record.output);
  });
  userConfig.generated.output = resolve(foundPath, userConfig.generated.output);
  if (userConfig.generated.outputReport) {
    userConfig.generated.outputReport = resolve(foundPath, userConfig.generated.outputReport);
  }
  userConfig.declarations.source = userConfig.declarations.source.map((path) => resolve(foundPath, path));

  if (!userConfig.nativeModule) {
    const parts = userConfig.name.split('.');
    const lastPart = parts.at(-1) ?? '';
    userConfig.nativeModule = `framework.${capitalize(lastPart)}NativeModule`;
  }

  return {
    ...userConfig,
    rootDirectory: foundPath,
  };
}
