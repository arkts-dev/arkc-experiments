# Copyright (c) 2021-2026 Huawei Device Co., Ltd.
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

add_custom_target(es2panda-api-abi-test
    COMMAND ruby ${CMAKE_CURRENT_SOURCE_DIR}/table_slots.rb
    COMMAND python3 ${CMAKE_CURRENT_SOURCE_DIR}/ast_tags.py
        --source ${ES2PANDA_ROOT}
        --generated-enums ${GENERATED_DIR}/es2panda_lib/es2panda_lib_enums.inc
        --compiler ${CMAKE_CXX_COMPILER}
        --work ${CMAKE_CURRENT_BINARY_DIR}
    DEPENDS ${ES2PANDA_ROOT}/public/abi.rb ${ES2PANDA_ROOT}/public/abi_slots.json
        gen_api ${CMAKE_CURRENT_SOURCE_DIR}/ast_tags.py ${CMAKE_CURRENT_SOURCE_DIR}/ast_node_tags.json
    VERBATIM
)
add_dependencies(es2panda_tests es2panda-api-abi-test)

# The runtime library must remain independently buildable from frontend sources.
if(CMAKE_GENERATOR MATCHES "Ninja" AND CMAKE_SYSTEM_NAME STREQUAL "Linux")
    add_custom_target(es2panda-runtime-boundary-test
        COMMAND python3 ${CMAKE_CURRENT_SOURCE_DIR}/runtime_boundary.py
            --build ${CMAKE_BINARY_DIR}
            --frontend ${ES2PANDA_ROOT}
            --runtime $<TARGET_FILE:arkruntime>
            --ninja ${CMAKE_MAKE_PROGRAM}
            --readelf ${CMAKE_READELF}
            --report ${CMAKE_CURRENT_BINARY_DIR}/runtime-boundary.json
        DEPENDS arkruntime
        VERBATIM)
    add_dependencies(es2panda_tests es2panda-runtime-boundary-test)
endif()
