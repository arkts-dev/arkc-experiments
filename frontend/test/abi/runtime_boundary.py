#!/usr/bin/env python3
# Copyright (c) 2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
# http://www.apache.org/licenses/LICENSE-2.0
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Keep frontend compilation and headers outside the runtime library boundary."""
import argparse
import json
import pathlib
import re
import shlex
import subprocess


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--build', type=pathlib.Path, required=True)
    parser.add_argument('--frontend', type=pathlib.Path, required=True)
    parser.add_argument('--runtime', type=pathlib.Path, required=True)
    parser.add_argument('--ninja', required=True)
    parser.add_argument('--readelf', required=True)
    parser.add_argument('--report', type=pathlib.Path, required=True)
    args = parser.parse_args()
    build, frontend = args.build.resolve(), args.frontend.resolve()
    commands = subprocess.run([args.ninja, '-C', str(build), '-t', 'commands', 'arkruntime'],
                              capture_output=True, text=True, check=True).stdout
    sources, objects, crossings = [], [], []
    for command in commands.splitlines():
        argv = shlex.split(command)
        if '-c' not in argv or '-o' not in argv:
            continue
        source = pathlib.Path(argv[argv.index('-c') + 1])
        if source.suffix not in ('.cpp', '.cc', '.cxx', '.c', '.S', '.s'):
            continue
        source = (source if source.is_absolute() else build / source).resolve()
        obj = argv[argv.index('-o') + 1]
        sources.append(str(source))
        objects.append(obj)
        if source.is_relative_to(frontend) or 'tools/es2panda/' in obj:
            crossings.append({'source': str(source), 'object': obj})
    if not sources:
        raise RuntimeError('No runtime compilation commands found; boundary was not checked')
    headers = subprocess.run([args.ninja, '-C', str(build), '-t', 'deps', *objects],
                             capture_output=True, text=True, check=True).stdout
    dependencies = {line.strip() for line in headers.splitlines() if line.startswith('    ')}
    resolved_headers = {(path if path.is_absolute() else build / path).resolve()
                        for path in map(pathlib.Path, dependencies)}
    header_crossings = sorted(str(path) for path in resolved_headers if path.is_relative_to(frontend))
    dynamic = subprocess.run([args.readelf, '-d', str(args.runtime)],
                             capture_output=True, text=True, check=True).stdout
    needed = re.findall(r'\(NEEDED\).*?\[(.*?)\]', dynamic)
    frontend_libraries = [name for name in needed if 'es2panda' in name or 'frontend' in name]
    result = {'runtime_compile_commands': len(sources), 'frontend_compilation_crossings': crossings,
              'frontend_header_crossings': header_crossings, 'needed_libraries': needed,
              'frontend_library_crossings': frontend_libraries}
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(result, indent=2) + '\n')
    if crossings or header_crossings or frontend_libraries:
        raise RuntimeError('Runtime/frontend boundary violation: ' + json.dumps(result))
    print(f'Runtime boundary passed: {len(sources)} prerequisite compile commands; '
          'no frontend sources, headers or shared libraries.')


if __name__ == '__main__':
    main()
