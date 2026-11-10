# Copyright (c) 2025 Huawei Device Co., Ltd.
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


panda_add_library(ani_interface INTERFACE)
# LLVM omits source mappings for system headers even when their inline wrappers
# have profile counters. Keep our first-party ANI wrappers mapped in coverage builds.
if(USE_LLVM_COV_TOOLS)
    panda_target_include_directories(ani_interface
        INTERFACE ${PANDA_ETS_PLUGIN_SOURCE}/runtime/ani
    )
else()
    panda_target_include_directories(ani_interface
        SYSTEM INTERFACE ${PANDA_ETS_PLUGIN_SOURCE}/runtime/ani
    )
endif()
