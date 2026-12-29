..
    Copyright (c) 2024-2025 Huawei Device Co., Ltd.
    Licensed under the Apache License, Version 2.0 (the "License");
    you may not use this file except in compliance with the License.
    You may obtain a copy of the License at
    http://www.apache.org/licenses/LICENSE-2.0
    Unless required by applicable law or agreed to in writing, software
    distributed under the License is distributed on an "AS IS" BASIS,
    WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
    See the License for the specific language governing permissions and
    limitations under the License.

Enabling optional warnings
==========================

Pass ``--ets-warnings`` to enable both optional checks. To select one,
use ``--ets-warnings:enable=ets-suggest-final`` or
``--ets-warnings:enable=ets-annotation-unused-generic-alias-warn``.
An explicit disable takes precedence over enable.
Both checks require semantic lint, which is on by default.

Use ``--warnings-as-errors=true`` to reject a build with unsuppressed warnings.
