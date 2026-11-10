import fs from 'fs';
import path from 'path';
import typescript from '@rollup/plugin-typescript';
import resolve from '@rollup/plugin-node-resolve';
import commonjs from '@rollup/plugin-commonjs';
import inline from 'rollup-plugin-inline-string';

// chalk v5 uses package.json "imports" (#ansi-styles, #supports-color)
// which rollup doesn't resolve — so chalk gets bundled without its
// color-support sub-modules and silently outputs no color.
function resolveChalkImports() {
  return {
    name: 'resolve-chalk-imports',
    resolveId(source, importer) {
      if (source.startsWith('#')) {
        let dir = path.dirname(importer);
        while (dir !== '/') {
          const pkgPath = path.join(dir, 'package.json');
          if (fs.existsSync(pkgPath)) {
            const pkg = JSON.parse(fs.readFileSync(pkgPath, 'utf8'));
            const importMap = pkg.imports || {};
            for (const [key, val] of Object.entries(importMap)) {
              if (source === key) {
                const target = typeof val === 'string' ? val : (val.node || val.default);
                return path.join(dir, target);
              }
            }
            break;
          }
          dir = path.dirname(dir);
        }
      }
      return null;
    },
  };
}

export default {
  input: 'src/arkui3.ts',
  output: {
    file: 'dist/arkui3.js',
    format: 'cjs',
    sourcemap: false,
    exports: 'named',
  },
  external: [
    'fs',
    'path',
    'child_process',
    'os',
  ],
  plugins: [
    resolveChalkImports(),
    resolve({ preferBuiltins: true }),
    commonjs(),
    inline({
      extensions: ['.md'],
      minify: false,
    }),
    typescript({
      tsconfig: 'tsconfig.json',
      declaration: false,
      sourceMap: false,
    }),
  ],
};