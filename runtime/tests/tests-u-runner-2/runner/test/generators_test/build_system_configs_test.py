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

import json
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from unittest.mock import Mock

from runner.extensions.generators.ets_cts.build_system_configs import BuildSystemConfigs
from runner.extensions.suites.test_suites import TestSuite
from runner.options.config import Config
from runner.suites.preparation_step import CustomGeneratorTestPreparationStep
from runner.suites.step_utils import StepUtils
from runner.suites.test_metadata import TestMetadata


class BuildSystemConfigsTest(TestCase):
    def test_case_generation(self) -> None:
        with TemporaryDirectory() as directory:
            root = Path(directory)
            plugin = root / 'plugins/ets'
            manifest = plugin / 'tests/build-system-configs/base_tests/example/configs.json'
            manifest.parent.mkdir(parents=True)
            manifest.write_text(json.dumps({
                'arktsconfig.json': {
                    'package': '@panda/lib', 'rootDir': '.', 'files': ['a.ets', 'b.ets'],
                    'dependencies': {'@panda/dep': '${INTERMEDIATE}/dep.ets.abc'}
                },
                'pre/arktsconfig.json': {'baseUrl': 'pre', 'outDir': 'out'}
            }), encoding='utf-8')
            (plugin / 'stdlib-packages.txt').write_text('std/core\narkruntime/debug explicit\narkruntime/unsafe explicit\nstd/new\n', encoding='utf-8')
            config = Mock(spec=Config)
            config.general = Mock(static_core_root=root, build=root / 'build', gn_build=False)
            config.test_suite = Mock(test_root=root / 'suite', work_dir=str(root / 'work'))
            generator = BuildSystemConfigs(config)
            for mode in ('metadata', 'binary-metadata'):
                case = Path('24.build_system') / mode / 'base_tests/example'
                output = root / 'work/gen' / case / 'pre/a.ets'
                self.assertTrue(generator.generate_for_test(root / 'suite' / case / 'pre/a.ets', output))
                generated = output.parent.parent
                data = json.loads((generated / 'arktsconfig.json').read_text(encoding='utf-8'))
                options = data['compilerOptions']
                self.assertEqual(options['rootDir'], str(generated))
                self.assertEqual(options['cacheDir'], str(generated / 'decls'))
                self.assertEqual(options['package'], '@panda/lib')
                self.assertEqual(data['files'], [str(generated / name) for name in ('a.ets', 'b.ets')])
                self.assertEqual(options['dependencies']['@panda/dep'], {
                    'path': str(root / 'work/intermediate' / case / 'dep.ets.abc.etsd')})
                self.assertEqual(options['dependencies']['std/new'], {
                    'path': str(root / 'build/plugins/ets/etsstdlib.abc.etsd'),
                    'language': 'ets', 'ohmUrl': 'std/new'})
                self.assertIn('arkruntime/debug', options['dependencies'])
                self.assertIn('arkruntime/unsafe', options['dependencies'])
                pre = json.loads((output.parent / 'arktsconfig.json').read_text(encoding='utf-8'))
                self.assertNotIn('files', pre)
                self.assertNotIn('package', pre['compilerOptions'])
                self.assertEqual(pre['compilerOptions']['baseUrl'], str(output.parent))
                self.assertEqual(pre['compilerOptions']['outDir'], str(generated / 'out'))
                main = generated / 'a.ets'
                main.write_text('/*---\narktsconfig: arktsconfig.json\n---*/\n', encoding='utf-8')
                self.assertEqual(TestMetadata.get_metadata(main).package, '@panda/lib.a')

    def test_reuse_invalidates_changed_inputs(self) -> None:
        with TemporaryDirectory() as directory:
            root = Path(directory)
            plugin = root / 'plugins/ets'
            manifest = plugin / 'tests/build-system-configs/base_tests/example/configs.json'
            manifest.parent.mkdir(parents=True)
            manifest.write_text('{"arktsconfig.json": {}}', encoding='utf-8')
            inventory = plugin / 'stdlib-packages.txt'
            inventory.write_text('std/core\n', encoding='utf-8')
            chapter = root / 'suite/24.build_system'
            relative = Path('metadata/base_tests/example/a.ets')
            source = chapter / relative
            source.parent.mkdir(parents=True)
            source.touch()
            generated = root / 'work/gen'
            target = generated / '24.build_system'
            output = target / relative
            config = Mock(spec=Config)
            config.general = Mock(static_core_root=root, build=root / 'build', gn_build=False)
            collection = Mock(name='collection')
            collection.name = '24.build_system'
            collection.generator_class = ('runner.extensions.generators.ets_cts.'
                                          'ets_templates_generator.EtsTemplatesGenerator')
            config.test_suite = Mock(test_root=root / 'suite', work_dir=str(root / 'work'),
                                     collections=[collection])
            config.test_suite.extension.return_value = 'ets'
            step = CustomGeneratorTestPreparationStep(chapter, test_gen_path=target, config=config,
                                                      collection=collection, extension='ets')

            def generate(_force: bool) -> list[Path]:
                BuildSystemConfigs(config).generate_for_test(source, output)
                output.touch()
                return [output]

            transform = Mock(side_effect=generate)
            step.transform = transform  # type: ignore[method-assign]
            suite = TestSuite.__new__(TestSuite)
            suite.config = config
            suite._TestSuite__work_dir = Mock(gen=generated)  # type: ignore[attr-defined]
            suite._preparation_steps = [step]
            prepare = suite._TestSuite__prepare_test_files  # type: ignore[attr-defined]
            self.assertEqual(prepare(False), [output])
            self.assertEqual(prepare(False), [output])
            self.assertEqual(transform.call_count, 1)
            inventory.write_text('std/core\nstd/new\n', encoding='utf-8')
            prepare(False)
            self.assertEqual(transform.call_count, 2)
            path = output.parent / 'arktsconfig.json'
            self.assertIn('std/new', json.loads(path.read_text())['compilerOptions']['dependencies'])
            manifest.write_text('{"arktsconfig.json": {"package": "changed"}}', encoding='utf-8')
            prepare(False)
            self.assertEqual(transform.call_count, 3)
            self.assertEqual(json.loads(path.read_text())['compilerOptions']['package'], 'changed')
            (generated / StepUtils.GENERATOR_INPUTS).unlink()
            prepare(False)
            self.assertEqual(transform.call_count, 4)
