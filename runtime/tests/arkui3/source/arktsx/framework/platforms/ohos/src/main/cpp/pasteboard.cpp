/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include <cstring>
#include <database/pasteboard/oh_pasteboard.h>
#include <database/udmf/udmf.h>
#include <database/udmf/uds.h>

#include "xlog.h"

namespace PasteboardProvider {

char* read() {
    OH_Pasteboard* pb = OH_Pasteboard_Create();
    if (!pb) {
        XLOGE("[PasteboardProvider] OH_Pasteboard_Create failed");
        return nullptr;
    }

    int status = 0;
    OH_UdmfData* data = OH_Pasteboard_GetData(pb, &status);
    if (!data || status != 0) {
        OH_Pasteboard_Destroy(pb);
        return nullptr;
    }

    OH_UdsPlainText* plainText = OH_UdsPlainText_Create();
    if (!plainText) {
        OH_UdmfData_Destroy(data);
        OH_Pasteboard_Destroy(pb);
        return nullptr;
    }

    char* result = nullptr;
    int rc = OH_UdmfData_GetPrimaryPlainText(data, plainText);
    if (rc == 0) {
        const char* content = OH_UdsPlainText_GetContent(plainText);
        if (content) {
            size_t len = strlen(content);
            result = new char[len + 1];
            memcpy(result, content, len + 1);
        }
    }

    OH_UdsPlainText_Destroy(plainText);
    OH_UdmfData_Destroy(data);
    OH_Pasteboard_Destroy(pb);

    return result;
}

void write(const char* text) {
    if (!text) return;

    OH_Pasteboard* pb = OH_Pasteboard_Create();
    if (!pb) {
        XLOGE("[PasteboardProvider] OH_Pasteboard_Create failed");
        return;
    }

    OH_UdmfData* data = OH_UdmfData_Create();
    OH_UdmfRecord* record = OH_UdmfRecord_Create();
    OH_UdsPlainText* plainText = OH_UdsPlainText_Create();

    if (!data || !record || !plainText) {
        XLOGE("[PasteboardProvider] failed to create UDMF objects for clipboard write");
        if (plainText) OH_UdsPlainText_Destroy(plainText);
        if (record) OH_UdmfRecord_Destroy(record);
        if (data) OH_UdmfData_Destroy(data);
        OH_Pasteboard_Destroy(pb);
        return;
    }

    OH_UdsPlainText_SetContent(plainText, text);
    OH_UdmfRecord_AddPlainText(record, plainText);
    OH_UdmfData_AddRecord(data, record);

    int rc = OH_Pasteboard_SetData(pb, data);
    if (rc != 0) {
        XLOGE("[PasteboardProvider] OH_Pasteboard_SetData failed, status=%{public}d", rc);
    }

    OH_UdsPlainText_Destroy(plainText);
    OH_UdmfRecord_Destroy(record);
    OH_UdmfData_Destroy(data);
    OH_Pasteboard_Destroy(pb);
}

} // namespace PasteboardProvider
