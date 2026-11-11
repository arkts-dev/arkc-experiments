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

if (PANDA_ENABLE_ADDRESS_SANITIZER OR PANDA_ENABLE_THREAD_SANITIZER)
    return()
endif()

# Some fixtures use deprecated package syntax or omit exported return types.
add_custom_target(declgen-ets-test)

set(ETS_TESTS
    pckg/test
    annotation
    enum1
    enum2
    export_directives_1
    export_directives_2
    func_union
    global
    namespace_ret
    nested
    optional
    optional_2
    overload_1
    overload_2
    overload
    protected_field
    test
)

set(WORKING_DIR ${CMAKE_CURRENT_BINARY_DIR}/ets)
file(MAKE_DIRECTORY ${WORKING_DIR})

foreach(test_file IN LISTS ETS_TESTS)
    set(INPUT_FILE ${CMAKE_CURRENT_SOURCE_DIR}/ets/${test_file}.ets)
    set(EXPECTED_FILE ${CMAKE_CURRENT_SOURCE_DIR}/ets/expected/${test_file}.txt)
    set(OUTPUT_FILE ${WORKING_DIR}/${test_file}.d.ets)
    set(STAMP_FILE ${WORKING_DIR}/${test_file}.stamp)
    string(REPLACE "/" "_" TARGET_NAME ${test_file})

    add_custom_command(
        OUTPUT ${OUTPUT_FILE}
        COMMAND ${CMAKE_COMMAND} -E env
            LD_LIBRARY_PATH=${CMAKE_LIBRARY_OUTPUT_DIRECTORY} ${PANDA_RUN_PREFIX}
            $<TARGET_FILE:es2panda> --generate-decl:enabled --generate-decl:path=${OUTPUT_FILE}
            --opt-level=0 ${INPUT_FILE}
        WORKING_DIRECTORY ${WORKING_DIR}
        DEPENDS ${INPUT_FILE} es2panda
        VERBATIM
    )

    add_custom_command(
        OUTPUT ${STAMP_FILE}
        COMMAND ${CMAKE_COMMAND} -E compare_files ${OUTPUT_FILE} ${EXPECTED_FILE}
        COMMAND ${CMAKE_COMMAND} -E touch ${STAMP_FILE}
        WORKING_DIRECTORY ${WORKING_DIR}
        DEPENDS ${OUTPUT_FILE} ${EXPECTED_FILE}
        VERBATIM
    )

    add_custom_target(declgen-ets-test_${TARGET_NAME}
        DEPENDS ${STAMP_FILE}
    )
    add_dependencies(declgen-ets-test_${TARGET_NAME} es2panda)
    add_dependencies(declgen-ets-test declgen-ets-test_${TARGET_NAME})
endforeach()
