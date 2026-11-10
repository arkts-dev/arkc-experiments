import fs from 'fs';
import path from 'path';
import resolve from '@rollup/plugin-node-resolve';
import commonjs from '@rollup/plugin-commonjs';
import json from '@rollup/plugin-json';

const BUILTINS = [
  'fs',
  'path',
  'os',
  'url',
  'http',
  'https',
  'crypto',
  'process',
  'child_process'
];

function makeExecutable() {
  return {
    name: 'make-executable',
    writeBundle({ file }) {
      fs.chmodSync(file, 0o755);
    },
  };
}

function copyShellWrapper() {
  return {
    name: 'copy-shell-wrapper',
    writeBundle() {
      fs.copyFileSync('oh-tool', 'dist/oh-tool');
      fs.chmodSync('dist/oh-tool', 0o755);
    },
  };
}

// chalk v5 uses package.json "imports" (#ansi-styles, #supports-color)
// which rollup doesn't resolve — so chalk gets bundled without its
// color-support sub-modules and silently outputs no color.
function resolveChalkImports() {
  return {
    name: 'resolve-chalk-imports',
    resolveId(source, importer) {
      if (source.startsWith('#')) {
        // Walk up from importer dir to find package.json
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
  external(id) {
    if (BUILTINS.includes(id)) return true;
    return false;
  },
  // Fail the build instead of silently emitting an external import that
  // crashes at runtime (dist must stay self-contained).
  onwarn(warning, warn) {
    if (warning.code === 'UNRESOLVED_IMPORT') {
      throw new Error(`Unresolved import '${warning.source}' imported by ${warning.importer} — add it to dependencies so rollup can bundle it`);
    }
    warn(warning);
  },
  plugins: [
    resolveChalkImports(),
    resolve({ preferBuiltins: true }),
    commonjs(),
    json(),
    makeExecutable(),
    copyShellWrapper(),
  ],
  input: 'cli/cli.mjs',
  output: {
    file: 'dist/oh-tool.mjs',
    format: 'es',
    sourcemap: false,
    inlineDynamicImports: true,
  },
};
