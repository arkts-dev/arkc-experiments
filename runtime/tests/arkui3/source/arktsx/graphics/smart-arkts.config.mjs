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

// @ts-check
import { defineConfig } from '@idlizer/ui2abc/smart-arkts';

export default defineConfig({
  targets: {
    lib: {
      package: "arktsx.graphics",
      baseUrl: "./lib",
      include: [
        "./lib/**/*.ets",
      ],
      exports: {
        "#handwritten": "./lib/handwritten",
      },
      executable: {
        main: "arktsx.graphics.main.ETSGLOBAL::main",
      },
      dependencies: [
        { external: { name: "@koalaui/compat", targetId: "lib" } },
        { external: { name: "@koalaui/common", targetId: "lib" } },
        { external: { name: "@koalaui/interop", targetId: "lib" } },
        { external: { name: "arktsx.io", targetId: "lib" } },
      ],
    },
    // The package's own test suite (`arkts test`). The target must exist in the
    // expert configuration — arkts does not inject a conventional `test` target
    // in expert mode; baseUrl points at the sibling test/ source dir.
    test: {
      package: "arktsx.graphics/test",
      baseUrl: "./test",
      include: [
        "./test/**/*.ets",
      ],
      dependencies: [
        { internal: { target: "lib" } },
        { external: { name: "@koalaui/harness", targetId: "lib" } },
        { external: { name: "arktsx.io", targetId: "lib" } },
      ],
    },
  },
});
