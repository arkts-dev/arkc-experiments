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

add_custom_target(declgen-ets-test)

set(WORKING_DIR ${CMAKE_CURRENT_BINARY_DIR}/ets)
file(MAKE_DIRECTORY ${WORKING_DIR}/pckg)
configure_file(ets/export.ets "${WORKING_DIR}/export.ets" COPYONLY)

function(add_declgen_test test_file)
    set(INPUT_FILE ${CMAKE_CURRENT_SOURCE_DIR}/ets/${test_file}.ets)
    # A consumer imports the declaration emitted by its producer.
    set(inputs ${INPUT_FILE})
    if(ARGC GREATER 1)
        configure_file("${INPUT_FILE}" "${WORKING_DIR}/${test_file}.ets" COPYONLY)
        set(INPUT_FILE ${WORKING_DIR}/${test_file}.ets)
        set(inputs ${INPUT_FILE} ${WORKING_DIR}/${ARGV1}.d.ets)
    endif()
    set(EXPECTED_FILE ${CMAKE_CURRENT_SOURCE_DIR}/ets/expected/${test_file}.txt)
    set(OUTPUT_FILE ${WORKING_DIR}/${test_file}.d.ets)
    set(STAMP_FILE ${WORKING_DIR}/${test_file}.stamp)
    string(REPLACE "/" "_" TARGET_NAME ${test_file})

    add_custom_command(
        OUTPUT ${OUTPUT_FILE}
        COMMAND ${CMAKE_COMMAND} -E env
            LD_LIBRARY_PATH=${CMAKE_LIBRARY_OUTPUT_DIRECTORY} ${PANDA_RUN_PREFIX}
            $<TARGET_FILE:es2panda> --generate-decl:enabled --generate-decl:path=${OUTPUT_FILE}
            --opt-level=0 --output=${OUTPUT_FILE}.abc ${INPUT_FILE}
        WORKING_DIRECTORY ${WORKING_DIR}
        DEPENDS ${inputs} es2panda
        VERBATIM
    )

    add_custom_command(
        OUTPUT ${STAMP_FILE}
        COMMAND ${CMAKE_COMMAND} -E compare_files ${OUTPUT_FILE} ${EXPECTED_FILE}
        COMMAND ${CMAKE_COMMAND} -E env
            LD_LIBRARY_PATH=${CMAKE_LIBRARY_OUTPUT_DIRECTORY} ${PANDA_RUN_PREFIX}
            $<TARGET_FILE:es2panda> --opt-level=0 --output=${OUTPUT_FILE}.checked.abc ${OUTPUT_FILE}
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
endfunction()

add_declgen_test(pckg/test)
add_declgen_test(annotation)
add_declgen_test(enum1)
add_declgen_test(enum2 enum1)
add_declgen_test(export_directives_1)
add_declgen_test(export_directives_2 export_directives_1)
add_declgen_test(func_union)
add_declgen_test(global)
add_declgen_test(namespace_ret)
add_declgen_test(nested)
add_declgen_test(optional)
add_declgen_test(optional_2)
add_declgen_test(overload_1)
add_declgen_test(overload_2 overload_1)
add_declgen_test(overload)
add_declgen_test(protected_field)
add_declgen_test(test)
