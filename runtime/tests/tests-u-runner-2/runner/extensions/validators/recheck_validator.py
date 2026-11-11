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
import re
from typing import TYPE_CHECKING

from runner.enum_types.validation_result import ValidationResult, ValidatorFailKind
from runner.extensions.validators.ivalidator import IValidator
from runner.options.options_step import StepKind
from runner.options.options_step_utils import StepFields

if TYPE_CHECKING:
    from runner.suites.test_standard_flow import TestStandardFlow


class RecheckValidator(IValidator):
    """Compare initial rejection with rechecking, without masking new failures."""

    def __init__(self) -> None:
        super().__init__()
        self.add(StepKind.COMPILER.value, self.validate)

    @staticmethod
    def failed(message: str) -> ValidationResult:
        return ValidationResult(passed=False, kind=ValidatorFailKind.STEP_FAILED, description=message)

    @classmethod
    def validate(cls, test: "TestStandardFlow", step: StepFields, output: str,
                 error: str, return_code: int) -> ValidationResult:
        if step.step_name == "baseline":
            if return_code == 0:
                return ValidationResult(passed=True)
            if return_code == 1 and re.search(r"(?:Syntax|Semantic) error ES[YE][0-9]+", output):
                return ValidationResult(passed=True)
            return cls.failed(f"Initial check did not complete normally: {return_code}")

        baseline = next((report for report in reversed(test.step_reports) if report.name == "baseline"), None)
        if baseline is None:
            return cls.failed("Missing initial-check report")
        if return_code != baseline.cmd_return_code:
            return cls.failed(f"Recheck changed return code {baseline.cmd_return_code} to {return_code}")
        if return_code == 1 and (output != baseline.cmd_output or error != baseline.cmd_error):
            return cls.failed("Recheck changed the initial rejection diagnostics")
        return ValidationResult(passed=True)
