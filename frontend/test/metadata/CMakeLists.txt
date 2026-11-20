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

add_subdirectory(utils)

ets2panda_add_gtest(es2panda_metadata_test
    LIBRARIES abc2program
    CPP_SOURCES abc.cpp
    CPP_SOURCES import.cpp
    CPP_SOURCES serialization.cpp
)

panda_target_compile_definitions(es2panda_metadata_test PRIVATE TEST_DATA_PATH="${CMAKE_CURRENT_SOURCE_DIR}/testData/")