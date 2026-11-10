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

import { builtinModules } from 'node:module'
import typescript from '@rollup/plugin-typescript'

// Node built-ins (crypto, fs, path) are resolved at runtime, never bundled.
const external = builtinModules.concat(builtinModules.map((mod) => `node:${mod}`))

export default {
  input: {
    generator: 'src/generator.ts',
    cli: 'src/cli.ts',
  },
  external,
  plugins: [
    typescript({
      tsconfig: './tsconfig.json',
      // Type declarations are emitted separately via `tsc --emitDeclarationOnly`.
      declaration: false,
      declarationMap: false,
    }),
  ],
  output: {
    dir: 'dist',
    format: 'cjs',
    entryFileNames: '[name].js',
    exports: 'named',
    sourcemap: true,
    // Make the CLI entry directly executable via `node dist/cli.js` or npm bin.
    banner: (chunk) => (chunk.name === 'cli' ? '#!/usr/bin/env node' : ''),
  },
}
