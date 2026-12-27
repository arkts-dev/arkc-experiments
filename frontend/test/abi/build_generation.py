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
import os
from pathlib import Path
import subprocess
import tempfile


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--runtime', type=Path, required=True)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix='frontend-generation-') as directory:
        folder = Path(directory)
        yaml_file = folder / 'data.yaml'
        yaml_file.write_text('value: 5\n', encoding='utf-8')
        sentinel = 1_000_000_000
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
