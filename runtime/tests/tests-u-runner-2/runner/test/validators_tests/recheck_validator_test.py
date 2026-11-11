#!/usr/bin/env python3
# -- coding: utf-8 --
#
# Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
#
from types import SimpleNamespace
from unittest import TestCase

from runner.extensions.validators.recheck_validator import RecheckValidator
from runner.options.options_step_utils import StepFields


class RecheckValidatorTest(TestCase):
    def check(self, name, code, output="", error="", baseline=None):
        reports = [] if baseline is None else [SimpleNamespace(
            name="baseline", cmd_return_code=baseline[0], cmd_output=baseline[1], cmd_error=baseline[2])]
        return RecheckValidator.validate(SimpleNamespace(step_reports=reports),
                                        StepFields("compiler", name), output, error, code).passed

    def test_initial_check_requires_normal_completion(self):
        self.assertTrue(self.check("baseline", 0))
        self.assertTrue(self.check("baseline", 1, "Semantic error ESE0208: invalid access"))
        for code, output in [(-11, ""), (2, ""), (1, ""), (1, "Fatal error F0013: invalid config")]:
            self.assertFalse(self.check("baseline", code, output))

    def test_valid_input_must_recheck_successfully(self):
        self.assertTrue(self.check("es2panda", 0, baseline=(0, "", "")))
        self.assertFalse(self.check("es2panda", 1, baseline=(0, "", "")))
        self.assertFalse(self.check("es2panda", -11, baseline=(0, "", "")))

    def test_invalid_input_must_preserve_rejection(self):
        diagnostic = "Semantic error ESE0208: invalid access"
        baseline = (1, diagnostic, "")
        self.assertTrue(self.check("es2panda", 1, diagnostic, baseline=baseline))
        self.assertFalse(self.check("es2panda", 0, baseline=baseline))
        self.assertFalse(self.check("es2panda", 1, diagnostic + "extra error", baseline=baseline))
        self.assertFalse(self.check("es2panda", 1, diagnostic, "unexpected stderr", baseline))
        self.assertFalse(self.check("es2panda", -11, diagnostic, baseline=baseline))

    def test_missing_baseline_is_a_failure(self):
        self.assertFalse(self.check("es2panda", 0))

    def test_uses_current_input_baseline_after_dependency_reports(self):
        diagnostic = "Semantic error ESE0208: invalid access"
        reports = [SimpleNamespace(name="baseline", cmd_return_code=0, cmd_output="", cmd_error=""),
                   SimpleNamespace(name="baseline", cmd_return_code=1, cmd_output=diagnostic, cmd_error="")]
        result = RecheckValidator.validate(SimpleNamespace(step_reports=reports),
                                           StepFields("compiler", "es2panda"), diagnostic, "", 1)
        self.assertTrue(result.passed)
