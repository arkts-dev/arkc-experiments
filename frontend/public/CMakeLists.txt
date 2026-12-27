# Copyright (c) 2021-2025 Huawei Device Co., Ltd.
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


set(CHECK_SOURCES ${ES2PANDA_ROOT}/scripts/check_build_system_consistency.py)
add_custom_target(es2panda-source-consistency
    COMMAND python3 -B ${CHECK_SOURCES} ${ES2PANDA_ROOT}
    VERBATIM)
add_dependencies(es2panda-lib es2panda-source-consistency)

set_property(
  SOURCE ../util/options.cpp
  APPEND
  PROPERTY COMPILE_DEFINITIONS
  ES2PANDA_DATE="${ARK_VERSION_DATE}" ES2PANDA_HASH="${ARK_VERSION_GIT_HASH}"
)

set(ES2PANDA_PUBLIC_SOURCES
    plugin.cpp
    ../util/generateBin.cpp
    ../util/options.cpp
)

if (PANDA_TARGET_WINDOWS)
    set(CMAKE_STATIC_LIBRARY_SUFFIX ".lib")
endif()

panda_frontend_add_library(es2panda-public ${PANDA_DEFAULT_LIB_TYPE} ${ES2PANDA_PUBLIC_SOURCES})
add_dependencies(es2panda-public es2panda-lib)

panda_target_include_directories(es2panda-public
    PUBLIC ${CMAKE_CURRENT_SOURCE_DIR}/include
    PRIVATE ${ES2PANDA_ROOT}/
    PRIVATE ${OUTPUT_DIR}
)

panda_target_compile_options(es2panda-public
  PRIVATE -fexceptions -Werror=shadow
)

panda_target_link_libraries(es2panda-public
  PUBLIC arkbase es2panda-lib
  PRIVATE arkbytecodeopt
)

panda_add_sanitizers(TARGET es2panda-public SANITIZERS
  ${PANDA_SANITIZERS_LIST})
