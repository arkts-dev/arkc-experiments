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

execute_process(COMMAND "${COMPILER}" --extension=ets --thread=0 --output=${OUTPUT} "${SOURCE}"
    RESULT_VARIABLE result OUTPUT_VARIABLE stdout ERROR_VARIABLE stderr)
if(NOT "${result}" STREQUAL "1" OR NOT "${stdout}${stderr}" MATCHES "ESE1324203[^\n]*findAndLoadClass[^\n]*overridden method is final")
    message(FATAL_ERROR "Expected final method diagnostic for ${SOURCE}, got ${result}: ${stdout}${stderr}")
endif()
