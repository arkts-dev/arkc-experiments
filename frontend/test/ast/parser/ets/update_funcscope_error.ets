/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

type UpdateFunc = (u: Map<string, Object>) => Map<string, Object>;
type ReducerFunc = (key: string) => Map<string, Object>;

export const updateIfChanged = (t: Map<string, Object>) => {
  const reducerFunc: ReducerFunc = (key) => {
    const value = u[key];
    const reduceResult = reduce(
      value as Map<string, Object>,
      (v: Map<string, Object>) => {
        const baseU = u;
        const updatedU: Map<string, Object> = {
          ...baseU,
          [key]: v
        };
        return update(updatedU);
      }
    );
    return reduceResult;
  };
};

/* @@? 19:14 Error Semantic error ESE71336: Exported variable 'updateIfChanged' requires a type annotation. */

/* @@? 21:19 Error Semantic error ESE0143: Cannot resolve name 'u'. */
/* @@? 25:23 Error Semantic error ESE0143: Cannot resolve name 'u'. */
/* @@? 28:11 Error Syntax error ESY0016: Unexpected token. */
/* @@? 30:16 Error Semantic error ESE0143: Cannot resolve name 'update'. */
