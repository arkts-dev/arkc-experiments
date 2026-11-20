#!/usr/bin/env python3
# Copyright (c) 2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.
"""Check that unchanged generator output does not dirty downstream C++ targets."""
import argparse
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--frontend', type=Path, required=True)
    parser.add_argument('--runtime', type=Path, required=True)
    args = parser.parse_args()
    sys.path.insert(0, str(args.frontend / 'public/headers_parser'))
    from parse_enum import parse_enum_class  # pylint: disable=import-outside-toplevel
    for declaration in ('enum class Forward : uint32_t;', 'enum class Forward:uint32_t;'):
        source = declaration + ' template<class T> void next() { int unrelated; }'
        end, parsed = parse_enum_class(source)
        assert end == source.index(';')
        assert parsed == {'name': 'Forward'}
    source = 'enum class Forward : uint32_t; enum class Defined { ZERO, ONE = 1 };'
    end, parsed = parse_enum_class(source, source.index('enum class Defined'))
    assert parsed['flags'] == ['ZERO', 'ONE']
    assert parsed['values'] == {'ZERO': 0, 'ONE': 1}
    module_path = args.frontend / 'public/headers_parser/file_tools.py'
    spec = importlib.util.spec_from_file_location('header_file_tools', module_path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    with tempfile.TemporaryDirectory(prefix='frontend-generation-') as directory:
        folder = Path(directory)
        yaml_file = folder / 'data.yaml'
        module.print_to_yaml(str(yaml_file), {'value': 5})
        original = yaml_file.read_bytes()
        sentinel = 1_000_000_000
        os.utime(yaml_file, ns=(sentinel, sentinel))
        module.print_to_yaml(str(yaml_file), {'value': 5})
        assert yaml_file.stat().st_mtime_ns == sentinel
        assert yaml_file.read_bytes() == original
        module.print_to_yaml(str(yaml_file), {'value': 6})
        assert yaml_file.stat().st_mtime_ns != sentinel
        assert yaml_file.read_bytes() != original
        api = folder / 'api.rb'
        api.write_text('', encoding='utf-8')
        template = folder / 'output.erb'
        template.write_text('literal <%= 2 + 3 %>\n', encoding='utf-8')
        output = folder / 'output.h'
        command = ['ruby', str(args.runtime / 'isa/gen.rb'), '--data', str(yaml_file),
                   '--api', str(api), '--template', str(template)]
        def generate(*extra):
            return subprocess.run(command + list(extra), check=False, capture_output=True)
        result = generate('--output', str(output))
        assert result.returncode == 0, result.stderr
        assert output.read_bytes() == b'literal 5\n'
        os.utime(output, ns=(sentinel, sentinel))
        result = generate('--output', str(output))
        assert result.returncode == 0, result.stderr
        assert output.stat().st_mtime_ns == sentinel
        assert generate().stdout == output.read_bytes()
        template.write_text('literal <%= 3 + 3 %>\n', encoding='utf-8')
        result = generate('--output', str(output))
        assert result.returncode == 0, result.stderr
        assert output.read_bytes() == b'literal 6\n'
        assert output.stat().st_mtime_ns != sentinel
        template.write_text('<%= raise "failed generation" %>', encoding='utf-8')
        result = generate('--output', str(output))
        assert result.returncode != 0
        assert output.read_bytes() == b'literal 6\n'
    print('Generator content and unchanged timestamps passed.')


if __name__ == '__main__':
    main()
