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

#include "device-interop.h"

#include <string>
#include <mutex>
#include <atomic>
#include <vector>
#include <cstring>

#if defined(KOALA_ANDROID)
#include "android/DeviceJni.h"
#endif

// Hardware-backed secret protection (see SecureStore.idl for the platform
// map). Ciphertext format everywhere: hex(nonce[12] || body), where body is
// AES-256-GCM ciphertext with the 16-byte tag appended — the platforms'
// default combined mode, so no bespoke framing.

#if defined(KOALA_OHOS)
#include "huks/native_huks_api.h"
#include "huks/native_huks_param.h"
#include "huks/native_huks_type.h"
#define HAS_OHOS_HUKS 1
#else
#define HAS_OHOS_HUKS 0
#endif

// Fill `n` bytes with cryptographically-secure randomness from the kernel.
// rand()/srand() are forbidden here: rand() is a deterministic LCG (this tree
// never seeds it), so a GCM nonce drawn from it repeats across process
// restarts under the persistent HUKS key — nonce reuse breaks AES-GCM.
static bool fillRandom(uint8_t* out, size_t n) {
    FILE* f = fopen("/dev/urandom", "rb");
    if (!f) return false;
    const size_t got = fread(out, 1, n, f);
    fclose(f);
    return got == n;
}

namespace {

struct SecureStoreState {
    std::mutex mutex; // guards lastResult/lastError and sim key
    int lastResult{DEVICE_OK};
    std::string lastError;
#if !defined(KOALA_OHOS) && !defined(KOALA_ANDROID)
    std::vector<uint8_t> simKey; // ARKTSX_DEVICE_SIMULATE only — NOT secure
#endif
};

std::string toHex(const uint8_t* data, size_t length) {
    static const char digits[] = "0123456789abcdef";
    std::string out;
    out.reserve(length * 2);
    for (size_t i = 0; i < length; i++) {
        out.push_back(digits[data[i] >> 4]);
        out.push_back(digits[data[i] & 0xF]);
    }
    return out;
}

int hexValue(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

bool fromHex(const std::string& hex, std::vector<uint8_t>& out) {
    if (hex.size() % 2 != 0) return false;
    out.clear();
    out.reserve(hex.size() / 2);
    for (size_t i = 0; i < hex.size(); i += 2) {
        const int hi = hexValue(hex[i]);
        const int lo = hexValue(hex[i + 1]);
        if (hi < 0 || lo < 0) return false;
        out.push_back(static_cast<uint8_t>((hi << 4) | lo));
    }
    return true;
}

KStringPtr makeSecureString(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}

} // namespace

static void deleteSecureStore(SecureStoreState* s) {
    delete s;
}

KNativePointer impl_SecureStore_GetFinalizer() {
    return fnPtr<SecureStoreState>(&deleteSecureStore);
}
KOALA_INTEROP_DIRECT_0(SecureStore_GetFinalizer, KNativePointer)

KNativePointer impl_SecureStore_Create() {
    return reinterpret_cast<KNativePointer>(new SecureStoreState());
}
KOALA_INTEROP_DIRECT_0(SecureStore_Create, KNativePointer)

#if defined(KOALA_OHOS) && HAS_OHOS_HUKS

namespace {

OH_Huks_Blob makeAliasBlob(const std::string& alias) {
    return OH_Huks_Blob{static_cast<uint32_t>(alias.size()),
                       reinterpret_cast<uint8_t*>(const_cast<char*>(alias.c_str()))};
}

struct OH_Huks_ParamSet* buildParamSet(const struct OH_Huks_Param* params, uint32_t count) {
    struct OH_Huks_ParamSet* set = nullptr;
    if (OH_Huks_InitParamSet(&set).errorCode != OH_HUKS_SUCCESS) return nullptr;
    if (OH_Huks_AddParams(set, params, count).errorCode != OH_HUKS_SUCCESS ||
        OH_Huks_BuildParamSet(&set).errorCode != OH_HUKS_SUCCESS) {
        OH_Huks_FreeParamSet(&set);
        return nullptr;
    }
    return set;
}

void freeParamSet(struct OH_Huks_ParamSet* set) {
    if (set) OH_Huks_FreeParamSet(&set);
}

std::string huksError(int32_t rc) {
    return "HUKS error " + std::to_string(rc);
}

} // namespace

KInt impl_SecureStore_GenerateKey(KNativePointer self, const KStringPtr& keyAlias) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s || keyAlias.isNull()) return DEVICE_ERROR_INVALID_PARAM;
    std::lock_guard<std::mutex> lock(s->mutex);
    const std::string alias(keyAlias.c_str(), keyAlias.length());
    struct OH_Huks_Param keyParams[] = {
        {OH_HUKS_TAG_ALGORITHM, { .uint32Param = OH_HUKS_ALG_AES }},
        {OH_HUKS_TAG_PURPOSE, { .uint32Param = OH_HUKS_KEY_PURPOSE_ENCRYPT | OH_HUKS_KEY_PURPOSE_DECRYPT }},
        {OH_HUKS_TAG_KEY_SIZE, { .uint32Param = OH_HUKS_AES_KEY_SIZE_256 }},
        {OH_HUKS_TAG_PADDING, { .uint32Param = OH_HUKS_PADDING_NONE }},
        {OH_HUKS_TAG_BLOCK_MODE, { .uint32Param = OH_HUKS_MODE_GCM }},
    };
    struct OH_Huks_ParamSet* params = buildParamSet(keyParams, sizeof(keyParams) / sizeof(keyParams[0]));
    if (!params) {
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = "HUKS param set init failed";
        return s->lastResult;
    }
    const OH_Huks_Blob aliasBlob = makeAliasBlob(alias);
    const int32_t rc = OH_Huks_GenerateKeyItem(&aliasBlob, params, nullptr).errorCode;
    freeParamSet(params);
    if (rc != 0) {
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = huksError(rc);
        return s->lastResult;
    }
    s->lastResult = DEVICE_OK;
    s->lastError.clear();
    return DEVICE_OK;
}
KOALA_INTEROP_2(SecureStore_GenerateKey, KInt, KNativePointer, KStringPtr)

KInt impl_SecureStore_HasKey(KNativePointer self, const KStringPtr& keyAlias) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s || keyAlias.isNull()) return 0;
    const std::string alias(keyAlias.c_str(), keyAlias.length());
    const OH_Huks_Blob aliasBlob = makeAliasBlob(alias);
    // This SDK's IsKeyItemExist has no bool out-param: success means the key
    // exists, OH_HUKS_ERR_CODE_ITEM_NOT_EXIST means it does not.
    return OH_Huks_IsKeyItemExist(&aliasBlob, nullptr).errorCode == OH_HUKS_SUCCESS ? 1 : 0;
}
KOALA_INTEROP_2(SecureStore_HasKey, KInt, KNativePointer, KStringPtr)

KInt impl_SecureStore_DeleteKey(KNativePointer self, const KStringPtr& keyAlias) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s || keyAlias.isNull()) return DEVICE_ERROR_INVALID_PARAM;
    const std::string alias(keyAlias.c_str(), keyAlias.length());
    const OH_Huks_Blob aliasBlob = makeAliasBlob(alias);
    const int32_t rc = OH_Huks_DeleteKeyItem(&aliasBlob, nullptr).errorCode;
    if (rc != 0) {
        std::lock_guard<std::mutex> lock(s->mutex);
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = huksError(rc);
        return s->lastResult;
    }
    std::lock_guard<std::mutex> lock(s->mutex);
    s->lastResult = DEVICE_OK;
    s->lastError.clear();
    return DEVICE_OK;
}
KOALA_INTEROP_2(SecureStore_DeleteKey, KInt, KNativePointer, KStringPtr)

KStringPtr impl_SecureStore_EncryptText(KNativePointer self, const KStringPtr& keyAlias, const KStringPtr& plainText) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s || keyAlias.isNull() || plainText.isNull()) return makeSecureString("");
    std::lock_guard<std::mutex> lock(s->mutex);
    const std::string alias(keyAlias.c_str(), keyAlias.length());
    const std::string plain(plainText.c_str(), plainText.length());

    // Per-operation 12-byte nonce, stored in front of the body.
    uint8_t nonce[12];
    struct OH_Huks_Param nonceParam = {OH_HUKS_TAG_NONCE, { .blob = {sizeof(nonce), nonce} }};
    struct OH_Huks_ParamSet* params = buildParamSet(&nonceParam, 1);
    if (!params) {
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = "HUKS param set init failed";
        return makeSecureString("");
    }
    // Fill the nonce after the param set references it. Drawn from the kernel
    // CSPRNG (see fillRandom) — a reused GCM nonce under the persistent key
    // would break confidentiality and integrity of every ciphertext.
    if (!fillRandom(nonce, sizeof(nonce))) {
        freeParamSet(params);
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = "secure random unavailable";
        return makeSecureString("");
    }

    const OH_Huks_Blob aliasBlob = makeAliasBlob(alias);
    uint8_t handleData[8] = {0}; // session handle, filled by InitSession
    OH_Huks_Blob session{sizeof(handleData), handleData};
    int32_t rc = OH_Huks_InitSession(&aliasBlob, params, &session, nullptr).errorCode;
    freeParamSet(params);
    if (rc != 0) {
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = huksError(rc);
        return makeSecureString("");
    }

    const OH_Huks_Blob in{static_cast<uint32_t>(plain.size()),
                         reinterpret_cast<uint8_t*>(const_cast<char*>(plain.data()))};
    // Combined GCM: Finish returns ciphertext with the tag appended.
    std::vector<uint8_t> out(in.size + 16);
    OH_Huks_Blob outBlob{static_cast<uint32_t>(out.size()), out.data()};
    rc = OH_Huks_FinishSession(&session, nullptr, &in, &outBlob).errorCode;
    if (rc != 0) {
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = huksError(rc);
        return makeSecureString("");
    }
    s->lastResult = DEVICE_OK;
    s->lastError.clear();
    std::string result = toHex(nonce, sizeof(nonce));
    result += toHex(out.data(), outBlob.size);
    return makeSecureString(result);
}
KOALA_INTEROP_3(SecureStore_EncryptText, KStringPtr, KNativePointer, KStringPtr, KStringPtr)

KStringPtr impl_SecureStore_DecryptText(KNativePointer self, const KStringPtr& keyAlias, const KStringPtr& cipherText) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s || keyAlias.isNull() || cipherText.isNull()) return makeSecureString("");
    std::lock_guard<std::mutex> lock(s->mutex);
    const std::string alias(keyAlias.c_str(), keyAlias.length());

    std::vector<uint8_t> blob;
    if (!fromHex(std::string(cipherText.c_str(), cipherText.length()), blob) || blob.size() < 12 + 16) {
        s->lastResult = DEVICE_ERROR_INVALID_PARAM;
        s->lastError = "ciphertext shorter than nonce+tag";
        return makeSecureString("");
    }
    const uint8_t* nonce = blob.data();
    const size_t bodySize = blob.size() - 12;
    const uint8_t* body = blob.data() + 12;

    struct OH_Huks_Param params[] = {
        {OH_HUKS_TAG_NONCE, { .blob = {12, const_cast<uint8_t*>(nonce)} }},
        {OH_HUKS_TAG_AE_TAG, { .blob = {16, const_cast<uint8_t*>(body + bodySize - 16)} }},
    };
    struct OH_Huks_ParamSet* paramSet = buildParamSet(params, sizeof(params) / sizeof(params[0]));
    if (!paramSet) {
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = "HUKS param set init failed";
        return makeSecureString("");
    }

    const OH_Huks_Blob aliasBlob = makeAliasBlob(alias);
    uint8_t handleData[8] = {0}; // session handle, filled by InitSession
    OH_Huks_Blob session{sizeof(handleData), handleData};
    int32_t rc = OH_Huks_InitSession(&aliasBlob, paramSet, &session, nullptr).errorCode;
    freeParamSet(paramSet);
    if (rc != 0) {
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = huksError(rc);
        return makeSecureString("");
    }

    std::vector<uint8_t> out(bodySize - 16); // strip the trailing tag
    OH_Huks_Blob outBlob{static_cast<uint32_t>(out.size()), out.data()};
    const OH_Huks_Blob in{static_cast<uint32_t>(bodySize - 16), const_cast<uint8_t*>(body)};
    rc = OH_Huks_FinishSession(&session, nullptr, &in, &outBlob).errorCode;
    if (rc != 0) {
        s->lastResult = DEVICE_ERROR_INVALID_PARAM;
        s->lastError = huksError(rc); // wrong key or tampered ciphertext
        return makeSecureString("");
    }
    s->lastResult = DEVICE_OK;
    s->lastError.clear();
    return makeSecureString(std::string(reinterpret_cast<char*>(out.data()), outBlob.size));
}
KOALA_INTEROP_3(SecureStore_DecryptText, KStringPtr, KNativePointer, KStringPtr, KStringPtr)

KInt impl_SecureStore_GetLastResult(KNativePointer self) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s) return DEVICE_ERROR_INVALID_PARAM;
    std::lock_guard<std::mutex> lock(s->mutex);
    return s->lastResult;
}
KOALA_INTEROP_DIRECT_1(SecureStore_GetLastResult, KInt, KNativePointer)

KStringPtr impl_SecureStore_GetLastErrorText(KNativePointer self) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s) return makeSecureString("");
    std::lock_guard<std::mutex> lock(s->mutex);
    return makeSecureString(s->lastError);
}
KOALA_INTEROP_1(SecureStore_GetLastErrorText, KStringPtr, KNativePointer)

#else // !KOALA_OHOS — Android bridge or simulation

KInt impl_SecureStore_GenerateKey(KNativePointer self, const KStringPtr& keyAlias) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s || keyAlias.isNull()) return DEVICE_ERROR_INVALID_PARAM;
    std::lock_guard<std::mutex> lock(s->mutex);
#if defined(KOALA_ANDROID)
    if (!devicejni::available()) {
        s->lastResult = DEVICE_ERROR_SERVICE_UNAVAILABLE;
        return s->lastResult;
    }
    if (!devicejni::secureStoreGenerate(keyAlias.c_str())) {
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = "AndroidKeyStore key generation failed";
        return s->lastResult;
    }
#else
    if (!deviceSimulationEnabled()) {
        s->lastResult = DEVICE_ERROR_UNSUPPORTED;
        s->lastError = "no secure-store backend; set ARKTSX_DEVICE_SIMULATE=1 for the (NOT secure) simulation";
        return s->lastResult;
    }
    s->simKey.assign(32, 0x5A);
#endif
    s->lastResult = DEVICE_OK;
    s->lastError.clear();
    return DEVICE_OK;
}
KOALA_INTEROP_2(SecureStore_GenerateKey, KInt, KNativePointer, KStringPtr)

KInt impl_SecureStore_HasKey(KNativePointer self, const KStringPtr& keyAlias) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s || keyAlias.isNull()) return 0;
#if defined(KOALA_ANDROID)
    if (!devicejni::available()) return 0;
    return devicejni::secureStoreHas(keyAlias.c_str()) ? 1 : 0;
#else
    std::lock_guard<std::mutex> lock(s->mutex);
    return s->simKey.empty() ? 0 : 1;
#endif
}
KOALA_INTEROP_2(SecureStore_HasKey, KInt, KNativePointer, KStringPtr)

KInt impl_SecureStore_DeleteKey(KNativePointer self, const KStringPtr& keyAlias) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s || keyAlias.isNull()) return DEVICE_ERROR_INVALID_PARAM;
    std::lock_guard<std::mutex> lock(s->mutex);
#if defined(KOALA_ANDROID)
    if (devicejni::available()) devicejni::secureStoreDelete(keyAlias.c_str());
#else
    s->simKey.clear();
#endif
    s->lastResult = DEVICE_OK;
    s->lastError.clear();
    return DEVICE_OK;
}
KOALA_INTEROP_2(SecureStore_DeleteKey, KInt, KNativePointer, KStringPtr)

KStringPtr impl_SecureStore_EncryptText(KNativePointer self, const KStringPtr& keyAlias, const KStringPtr& plainText) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s || keyAlias.isNull() || plainText.isNull()) return makeSecureString("");
    std::lock_guard<std::mutex> lock(s->mutex);
    const std::string alias(keyAlias.c_str(), keyAlias.length());
    const std::string plain(plainText.c_str(), plainText.length());
#if defined(KOALA_ANDROID)
    if (!devicejni::available()) {
        s->lastResult = DEVICE_ERROR_SERVICE_UNAVAILABLE;
        return makeSecureString("");
    }
    const char* cipher = devicejni::secureStoreEncrypt(alias.c_str(), plain.c_str());
    if (cipher == nullptr) {
        s->lastResult = DEVICE_ERROR_PLATFORM;
        s->lastError = "AndroidKeyStore encrypt failed";
        return makeSecureString("");
    }
    s->lastResult = DEVICE_OK;
    s->lastError.clear();
    return makeSecureString(cipher);
#else
    if (s->simKey.empty()) {
        s->lastResult = DEVICE_ERROR_NOT_ACTIVE;
        s->lastError = "no key generated";
        return makeSecureString("");
    }
    // NOT secure — deterministic obfuscation so tests can round-trip.
    std::string result = toHex(reinterpret_cast<const uint8_t*>("\0\0\0\0\0\0\0\0\0\0\0\0"), 12);
    for (size_t i = 0; i < plain.size(); i++) {
        result += toHex(reinterpret_cast<const uint8_t*>(&plain[i]), 1);
    }
    s->lastResult = DEVICE_OK;
    s->lastError.clear();
    return makeSecureString(result);
#endif
}
KOALA_INTEROP_3(SecureStore_EncryptText, KStringPtr, KNativePointer, KStringPtr, KStringPtr)

KStringPtr impl_SecureStore_DecryptText(KNativePointer self, const KStringPtr& keyAlias, const KStringPtr& cipherText) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s || keyAlias.isNull() || cipherText.isNull()) return makeSecureString("");
    std::lock_guard<std::mutex> lock(s->mutex);
    const std::string alias(keyAlias.c_str(), keyAlias.length());
    const std::string cipher(cipherText.c_str(), cipherText.length());
#if defined(KOALA_ANDROID)
    if (!devicejni::available()) {
        s->lastResult = DEVICE_ERROR_SERVICE_UNAVAILABLE;
        return makeSecureString("");
    }
    const char* plain = devicejni::secureStoreDecrypt(alias.c_str(), cipher.c_str());
    if (plain == nullptr) {
        s->lastResult = DEVICE_ERROR_INVALID_PARAM;
        s->lastError = "AndroidKeyStore decrypt failed (wrong key or tampered ciphertext)";
        return makeSecureString("");
    }
    s->lastResult = DEVICE_OK;
    s->lastError.clear();
    return makeSecureString(plain);
#else
    if (s->simKey.empty()) {
        s->lastResult = DEVICE_ERROR_NOT_ACTIVE;
        s->lastError = "no key generated";
        return makeSecureString("");
    }
    std::vector<uint8_t> blob;
    if (!fromHex(cipher, blob) || blob.size() < 12) {
        s->lastResult = DEVICE_ERROR_INVALID_PARAM;
        s->lastError = "ciphertext shorter than nonce";
        return makeSecureString("");
    }
    s->lastResult = DEVICE_OK;
    s->lastError.clear();
    return makeSecureString(std::string(reinterpret_cast<char*>(blob.data() + 12), blob.size() - 12));
#endif
}
KOALA_INTEROP_3(SecureStore_DecryptText, KStringPtr, KNativePointer, KStringPtr, KStringPtr)

KInt impl_SecureStore_GetLastResult(KNativePointer self) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s) return DEVICE_ERROR_INVALID_PARAM;
    std::lock_guard<std::mutex> lock(s->mutex);
    return s->lastResult;
}
KOALA_INTEROP_DIRECT_1(SecureStore_GetLastResult, KInt, KNativePointer)

KStringPtr impl_SecureStore_GetLastErrorText(KNativePointer self) {
    auto* s = reinterpret_cast<SecureStoreState*>(self);
    if (!s) return makeSecureString("");
    std::lock_guard<std::mutex> lock(s->mutex);
    return makeSecureString(s->lastError);
}
KOALA_INTEROP_1(SecureStore_GetLastErrorText, KStringPtr, KNativePointer)

#endif // platform selection
