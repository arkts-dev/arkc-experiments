/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#include "bridges.h"
#include "common-interop.h"
#include <android/log.h>
#include <cstdint>
#include <string>
#include <map>
#include <jni.h>

#define LOG_TAG "GraphicsAndroidParagraph"

// Mock ParagraphStyle implementation
// We use simple integer handles as mock pointers

struct TextStyles {
    KInt color = 0xFF000000;  // Default black
    KFloat fontSize = 24.0f;  // Default font size
    KInt fontWeight = 0;      // Normal weight
    KInt fontStyle = 0;       // Normal style
};


static uintptr_t nextParagraphStyleHandle = 1000;
static uintptr_t nextTextStyleHandle = 2000;
static uintptr_t nextStrutStyleHandle = 3000;
static uintptr_t nextParagraphBuilderHandle = 4000;
static uintptr_t nextParagraphHandle = 5000;
static uintptr_t nextParagraphCacheHandle = 6000;

// Simple storage for builder text and paragraph text
static std::map<uintptr_t, std::string> builderTexts;
static std::map<uintptr_t, std::string> paragraphTexts;
static std::map<uintptr_t, TextStyles> paragraphStyles;  // paragraph -> style

static std::map<uintptr_t, TextStyles> textStyles;
static std::map<uintptr_t, uintptr_t> builderActiveStyle;  // builder -> current style

// StaticLayout-based layout storage
static std::map<uintptr_t, jobject> paragraphLayouts;       // paragraph -> StaticLayout global ref
static std::map<uintptr_t, float> paragraphLayoutWidths;    // paragraph -> width used in layout
static std::map<uintptr_t, KInt> paragraphAlignments;       // paragraph -> alignment enum
static std::map<uintptr_t, KInt> paragraphMaxLines;         // paragraph -> max lines (0 = unlimited)

// ParagraphStyle-level storage (transferred to paragraph on Build)
static std::map<uintptr_t, KInt> psAlignments;              // paragraph style -> alignment
static std::map<uintptr_t, KInt> psMaxLines;                // paragraph style -> max lines
static std::map<uintptr_t, uintptr_t> builderPS;            // builder -> paragraph style

// Helper to convert handle to KNativePointer
static inline KNativePointer toHandle(uintptr_t h) {
    return reinterpret_cast<KNativePointer>(h);
}

static inline uintptr_t fromHandle(KNativePointer h) {
    return reinterpret_cast<uintptr_t>(h);
}

// Finalizer for ParagraphStyle (cleanup)
void deleteParagraphStyle(KNativePointer handle) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "deleteParagraphStyle: %p", (void*)handle);
}

KNativePointer impl_paragraph_ParagraphStyle_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteParagraphStyle);
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphStyle_GetFinalizer, KNativePointer)

// Create a new ParagraphStyle (returns a mock handle)
KNativePointer impl_paragraph_ParagraphStyle_Make() {
    KNativePointer handle = toHandle(nextParagraphStyleHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_Make: %p", (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphStyle_Make, KNativePointer)

// Equality check for ParagraphStyle
KBoolean impl_paragraph_ParagraphStyle_Equals(KNativePointer aPtr, KNativePointer bPtr) {
    return aPtr == bPtr;
}
KOALA_INTEROP_DIRECT_2(paragraph_ParagraphStyle_Equals, KBoolean, KNativePointer, KNativePointer)

// Get/Set StrutStyle (returns mock handle)
KNativePointer impl_paragraph_ParagraphStyle_GetStrutStyle(KNativePointer psPtr) {
    KNativePointer handle = toHandle(nextStrutStyleHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_GetStrutStyle: %p -> %p", (void*)psPtr, (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetStrutStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphStyle_SetStrutStyle(KNativePointer psPtr, KNativePointer stylePtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_SetStrutStyle: %p <- %p", (void*)psPtr, (void*)stylePtr);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetStrutStyle, KNativePointer, KNativePointer)

// Get/Set TextStyle (returns mock handle)
KNativePointer impl_paragraph_ParagraphStyle_GetTextStyle(KNativePointer psPtr) {
    KNativePointer handle = toHandle(nextTextStyleHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_GetTextStyle: %p -> %p", (void*)psPtr, (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetTextStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphStyle_SetTextStyle(KNativePointer psPtr, KNativePointer textStylePtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_SetTextStyle: %p <- %p", (void*)psPtr, (void*)textStylePtr);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetTextStyle, KNativePointer, KNativePointer)

// Get/Set Direction
KInt impl_paragraph_ParagraphStyle_GetDirection(KNativePointer psPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_GetDirection: %p -> 1 (LTR)", (void*)psPtr);
    return 1; // LTR
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetDirection, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetDirection(KNativePointer psPtr, KInt textDirection) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_SetDirection: %p <- %d", (void*)psPtr, textDirection);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetDirection, KNativePointer, KInt)

// Get/Set Alignment
KInt impl_paragraph_ParagraphStyle_GetAlignment(KNativePointer psPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_GetAlignment: %p -> 0 (LEFT)", (void*)psPtr);
    return 0; // LEFT
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetAlignment, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetAlignment(KNativePointer psPtr, KInt textAlign) {
    uintptr_t key = fromHandle(psPtr);
    psAlignments[key] = textAlign;
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_SetAlignment: %p <- %d (stored)", (void*)psPtr, textAlign);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetAlignment, KNativePointer, KInt)

// Get effective alignment (read-only)
KInt impl_paragraph_ParagraphStyle_GetEffectiveAlignment(KNativePointer psPtr) {
    return impl_paragraph_ParagraphStyle_GetAlignment(psPtr);
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetEffectiveAlignment, KInt, KNativePointer)

// MaxLinesCount
KInt impl_paragraph_ParagraphStyle_GetMaxLinesCount(KNativePointer psPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_GetMaxLinesCount: %p -> 0 (unlimited)", (void*)psPtr);
    return 0; // unlimited
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetMaxLinesCount, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetMaxLinesCount(KNativePointer psPtr, KInt count) {
    uintptr_t key = fromHandle(psPtr);
    psMaxLines[key] = count;
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_SetMaxLinesCount: %p <- %d (stored)", (void*)psPtr, count);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetMaxLinesCount, KNativePointer, KInt)

// UnlimitedLines (read-only)
KBoolean impl_paragraph_ParagraphStyle_GetUnlimitedLines(KNativePointer psPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_GetUnlimitedLines: %p -> true", (void*)psPtr);
    return 1; // true
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetUnlimitedLines, KBoolean, KNativePointer)

// Ellipsis - returns a String (KStringPtr)
KStringPtr impl_paragraph_ParagraphStyle_GetEllipsis(KNativePointer psPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_GetEllipsis: %p -> \"\"", (void*)psPtr);
    return KStringPtr(); // empty string
}
KOALA_INTEROP_1(paragraph_ParagraphStyle_GetEllipsis, KStringPtr, KNativePointer)

void impl_paragraph_ParagraphStyle_SetEllipsis(KNativePointer psPtr, const KStringPtr& ellipsis) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_SetEllipsis: %p <- \"%s\"", (void*)psPtr, ellipsis.c_str());
}
KOALA_INTEROP_V2(paragraph_ParagraphStyle_SetEllipsis, KNativePointer, KStringPtr)

// Ellipsized (read-only)
KBoolean impl_paragraph_ParagraphStyle_GetEllipsized(KNativePointer psPtr) {
    return 0; // false
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetEllipsized, KBoolean, KNativePointer)

// Height
KFloat impl_paragraph_ParagraphStyle_GetHeight(KNativePointer psPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_GetHeight: %p -> 0.0", (void*)psPtr);
    return 0.0f;
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetHeight, KFloat, KNativePointer)

void impl_paragraph_ParagraphStyle_SetHeight(KNativePointer psPtr, KFloat height) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_SetHeight: %p <- %f", (void*)psPtr, height);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetHeight, KNativePointer, KFloat)

// HeightMode
KInt impl_paragraph_ParagraphStyle_GetHeightMode(KNativePointer psPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetHeightMode, KInt, KNativePointer)

void impl_paragraph_ParagraphStyle_SetHeightMode(KNativePointer psPtr, KInt mode) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_SetHeightMode: %p <- %d", (void*)psPtr, mode);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphStyle_SetHeightMode, KNativePointer, KInt)

// HintingEnabled (read-only)
KBoolean impl_paragraph_ParagraphStyle_GetHintingEnabled(KNativePointer psPtr) {
    return 1; // true
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphStyle_GetHintingEnabled, KBoolean, KNativePointer)

// DisableHinting
void impl_paragraph_ParagraphStyle_DisableHinting(KNativePointer psPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_DisableHinting: %p", (void*)psPtr);
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphStyle_DisableHinting, KNativePointer)

// TextIndent - uses ValueArray<float>
void impl_paragraph_ParagraphStyle_SetTextIndent(KNativePointer psPtr, KFloat textIndent[4]) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_SetTextIndent: %p <- [%.2f, %.2f, %.2f, %.2f]",
        (void*)psPtr, textIndent[0], textIndent[1], textIndent[2], textIndent[3]);
}
KOALA_INTEROP_V2(paragraph_ParagraphStyle_SetTextIndent, KNativePointer, KFloat*)

void impl_paragraph_ParagraphStyle_GetTextIndent(KNativePointer psPtr, KFloat returnBuffer[4]) {
    returnBuffer[0] = 0.0f;
    returnBuffer[1] = 0.0f;
    returnBuffer[2] = 0.0f;
    returnBuffer[3] = 0.0f;
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphStyle_GetTextIndent: %p -> [0, 0, 0, 0]", (void*)psPtr);
}
KOALA_INTEROP_V2(paragraph_ParagraphStyle_GetTextIndent, KNativePointer, KFloat*)

// TextStyle mock implementations
void deleteTextStyle(KNativePointer handle) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "deleteTextStyle: %p", (void*)handle);
}

KNativePointer impl_paragraph_TextStyle_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteTextStyle);
}
KOALA_INTEROP_DIRECT_0(paragraph_TextStyle_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_TextStyle_Make() {
    KNativePointer handle = toHandle(nextTextStyleHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "TextStyle_Make: %p", (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_0(paragraph_TextStyle_Make, KNativePointer)

void impl_paragraph_TextStyle_SetFontFamilies(KNativePointer tsPtr, KStringList familiesArray) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "TextStyle_SetFontFamilies: %p (mock - no-op)", (void*)tsPtr);
}
KOALA_INTEROP_V2(paragraph_TextStyle_SetFontFamilies, KNativePointer, KStringList)

void impl_paragraph_TextStyle_SetFontStyle(KNativePointer tsPtr, KInt fontStyle[3]) {
    uintptr_t key = fromHandle(tsPtr);
    textStyles[key].fontWeight = fontStyle[0];
    textStyles[key].fontStyle = fontStyle[2];
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "TextStyle_SetFontStyle: %p [%d,%d,%d] (stored)",
        (void*)tsPtr, fontStyle[0], fontStyle[1], fontStyle[2]);
}
KOALA_INTEROP_V2(paragraph_TextStyle_SetFontStyle, KNativePointer, KInt*)

void impl_paragraph_TextStyle_SetFontSize(KNativePointer tsPtr, KFloat size) {
    uintptr_t key = fromHandle(tsPtr);
    textStyles[key].fontSize = size;
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "TextStyle_SetFontSize: %p -> %f (stored)", (void*)tsPtr, size);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetFontSize, KNativePointer, KFloat)

void impl_paragraph_TextStyle_SetColor(KNativePointer tsPtr, KInt color) {
    uintptr_t key = fromHandle(tsPtr);
    textStyles[key].color = color;
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "TextStyle_SetColor: %p -> 0x%x (stored)", (void*)tsPtr, color);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetColor, KNativePointer, KInt)

void impl_paragraph_TextStyle_SetDecorationStyle(KNativePointer tsPtr, KBoolean underline, KBoolean overline,
                                                   KBoolean lineThrough, KBoolean gaps, KInt color, KInt style, KFloat thicknessMultiplier) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "TextStyle_SetDecorationStyle: %p underline=%d overline=%d lineThrough=%d gaps=%d color=0x%x style=%d thickness=%.2f (mock - no-op)",
        (void*)tsPtr, underline, overline, lineThrough, gaps, color, style, thicknessMultiplier);
}
KOALA_INTEROP_DIRECT_V8(paragraph_TextStyle_SetDecorationStyle, KNativePointer, KBoolean, KBoolean, KBoolean, KBoolean, KInt, KInt, KFloat)

void impl_paragraph_TextStyle_SetTypeface(KNativePointer tsPtr, KNativePointer typefacePtr) {
    // Note: We don't store typeface references because they are JNI local references
    // that can become stale. Instead, we create typefaces on-demand from font weight/style.
    // Custom typefaces from fonts are not currently supported in the Android implementation.
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "TextStyle_SetTypeface: %p typeface=%p (not stored - using default typefaces)", (void*)tsPtr, (void*)typefacePtr);
}
KOALA_INTEROP_DIRECT_V2(paragraph_TextStyle_SetTypeface, KNativePointer, KNativePointer)

// StrutStyle mock implementations
void deleteStrutStyle(KNativePointer handle) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "deleteStrutStyle: %p", (void*)handle);
}

KNativePointer impl_paragraph_StrutStyle_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteStrutStyle);
}
KOALA_INTEROP_DIRECT_0(paragraph_StrutStyle_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_StrutStyle_Make() {
    KNativePointer handle = toHandle(nextStrutStyleHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "StrutStyle_Make: %p", (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_0(paragraph_StrutStyle_Make, KNativePointer)

// ParagraphBuilder mock implementations

void deleteParagraphBuilder(KNativePointer handle) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "deleteParagraphBuilder: %p", (void*)handle);
}

KNativePointer impl_paragraph_ParagraphBuilder_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteParagraphBuilder);
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphBuilder_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_ParagraphBuilder_Make(KNativePointer psPtr, KNativePointer fcPtr) {
    KNativePointer handle = toHandle(nextParagraphBuilderHandle++);
    uintptr_t key = fromHandle(handle);

    // Create a default style for this builder
    KNativePointer defaultStyle = toHandle(nextTextStyleHandle++);
    uintptr_t styleKey = fromHandle(defaultStyle);
    textStyles[styleKey] = TextStyles();  // Default values
    builderActiveStyle[key] = styleKey;

    // Store paragraph style reference for alignment/maxLines transfer on Build
    builderPS[key] = fromHandle(psPtr);

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphBuilder_Make: ps=%p fc=%p -> %p (style=%p)",
        (void*)psPtr, (void*)fcPtr, (void*)handle, (void*)defaultStyle);
    return handle;
}
KOALA_INTEROP_DIRECT_2(paragraph_ParagraphBuilder_Make, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_ParagraphBuilder_GetStyle(KNativePointer pbPtr) {
    KNativePointer handle = toHandle(nextParagraphStyleHandle++);
    uintptr_t builderKey = fromHandle(pbPtr);
    uintptr_t styleKey = fromHandle(handle);

    // Copy current style
    auto it = builderActiveStyle.find(builderKey);
    if (it != builderActiveStyle.end()) {
        textStyles[styleKey] = textStyles[it->second];
    }

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphBuilder_GetStyle: %p -> %p", (void*)pbPtr, (void*)handle);
    return handle;
}
KOALA_INTEROP_1(paragraph_ParagraphBuilder_GetStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphBuilder_PushStyle(KNativePointer pbPtr, KNativePointer tsPtr) {
    uintptr_t builderKey = fromHandle(pbPtr);
    uintptr_t styleKey = fromHandle(tsPtr);
    builderActiveStyle[builderKey] = styleKey;
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphBuilder_PushStyle: %p <- %p", (void*)pbPtr, (void*)tsPtr);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphBuilder_PushStyle, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphBuilder_PopStyle(KNativePointer pbPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphBuilder_PopStyle: %p", (void*)pbPtr);
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphBuilder_PopStyle, KNativePointer)

void impl_paragraph_ParagraphBuilder_AddText(KNativePointer pbPtr, const KStringPtr& text) {
    uintptr_t key = fromHandle(pbPtr);
    builderTexts[key] += text.c_str();
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphBuilder_AddText: %p <- \"%s\"", (void*)pbPtr, text.c_str());
}
KOALA_INTEROP_V2(paragraph_ParagraphBuilder_AddText, KNativePointer, KStringPtr)

void impl_paragraph_ParagraphBuilder_AddPlaceholder(KNativePointer pbPtr, KFloat style[4]) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphBuilder_AddPlaceholder: %p <- [%.2f, %.2f, %.2f, %.2f]",
        (void*)pbPtr, style[0], style[1], style[2], style[3]);
}
KOALA_INTEROP_V2(paragraph_ParagraphBuilder_AddPlaceholder, KNativePointer, KFloat*)

KNativePointer impl_paragraph_ParagraphBuilder_Build(KNativePointer pbPtr) {
    KNativePointer handle = toHandle(nextParagraphHandle++);
    uintptr_t paragraphKey = fromHandle(handle);
    uintptr_t builderKey = fromHandle(pbPtr);

    // Transfer text from builder to paragraph
    paragraphTexts[paragraphKey] = builderTexts[builderKey];
    builderTexts.erase(builderKey);

    // Transfer style from builder to paragraph
    auto styleIt = builderActiveStyle.find(builderKey);
    if (styleIt != builderActiveStyle.end()) {
        paragraphStyles[paragraphKey] = textStyles[styleIt->second];
        builderActiveStyle.erase(styleIt);
    }

    // Transfer alignment and maxLines from paragraph style to paragraph
    auto psIt = builderPS.find(builderKey);
    if (psIt != builderPS.end()) {
        uintptr_t psKey = psIt->second;
        auto alignIt = psAlignments.find(psKey);
        if (alignIt != psAlignments.end()) {
            paragraphAlignments[paragraphKey] = alignIt->second;
        }
        auto mlIt = psMaxLines.find(psKey);
        if (mlIt != psMaxLines.end()) {
            paragraphMaxLines[paragraphKey] = mlIt->second;
        }
        builderPS.erase(psIt);
    }

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphBuilder_Build: %p -> %p (text: \"%s\", color=0x%x, size=%.1f, align=%d, maxLines=%d)",
        (void*)pbPtr, (void*)handle, paragraphTexts[paragraphKey].c_str(),
        paragraphStyles[paragraphKey].color, paragraphStyles[paragraphKey].fontSize,
        paragraphAlignments.count(paragraphKey) ? paragraphAlignments[paragraphKey] : 0,
        paragraphMaxLines.count(paragraphKey) ? paragraphMaxLines[paragraphKey] : 0);
    return handle;
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphBuilder_Build, KNativePointer, KNativePointer)

// Helper: create Android TextPaint from stored TextStyles
static jobject createTextPaint(JNIEnv* env, const TextStyles& style) {
    jclass textPaintClass = findClass("android/text/TextPaint");
    jmethodID constructor = env->GetMethodID(textPaintClass, "<init>", "()V");
    jobject paint = env->NewObject(textPaintClass, constructor);

    jmethodID setAntiAlias = env->GetMethodID(textPaintClass, "setAntiAlias", "(Z)V");
    env->CallVoidMethod(paint, setAntiAlias, JNI_TRUE);

    jmethodID setColor = env->GetMethodID(textPaintClass, "setColor", "(I)V");
    env->CallVoidMethod(paint, setColor, style.color);

    jmethodID setTextSize = env->GetMethodID(textPaintClass, "setTextSize", "(F)V");
    env->CallVoidMethod(paint, setTextSize, style.fontSize);

    // Set typeface based on font weight/style
    jmethodID setTypeface = env->GetMethodID(textPaintClass, "setTypeface",
        "(Landroid/graphics/Typeface;)Landroid/graphics/Typeface;");
    jclass typefaceClass = findClass("android/graphics/Typeface");
    jmethodID defaultTypeface = env->GetStaticMethodID(typefaceClass, "defaultFromStyle",
        "(I)Landroid/graphics/Typeface;");

    int androidStyle = 0;  // NORMAL
    if (style.fontWeight >= 700) androidStyle = 1;  // BOLD
    if (style.fontStyle != 0) androidStyle |= 2;     // ITALIC

    jobject typefaceObj = env->CallStaticObjectMethod(typefaceClass, defaultTypeface, androidStyle);
    if (typefaceObj != nullptr) {
        env->CallObjectMethod(paint, setTypeface, typefaceObj);
        env->DeleteLocalRef(typefaceObj);
    }

    return paint;
}

// Helper: map Skia alignment enum to Android Layout.Alignment
// Skia: LEFT=1, CENTER=2, RIGHT=3, START=4, END=5
// Android: ALIGN_NORMAL, ALIGN_CENTER, ALIGN_OPPOSITE
static jobject getAndroidAlignment(JNIEnv* env, uintptr_t paragraphKey) {
    jclass alignmentClass = findClass("android/text/Layout$Alignment");
    jfieldID alignNormalID = env->GetStaticFieldID(alignmentClass, "ALIGN_NORMAL",
        "Landroid/text/Layout$Alignment;");
    jfieldID alignCenterID = env->GetStaticFieldID(alignmentClass, "ALIGN_CENTER",
        "Landroid/text/Layout$Alignment;");
    jfieldID alignOppositeID = env->GetStaticFieldID(alignmentClass, "ALIGN_OPPOSITE",
        "Landroid/text/Layout$Alignment;");

    jobject alignment;
    int skiaAlign = 1;  // default LEFT
    auto it = paragraphAlignments.find(paragraphKey);
    if (it != paragraphAlignments.end()) {
        skiaAlign = it->second;
    }

    switch (skiaAlign) {
        case 2:  // CENTER
            alignment = env->GetStaticObjectField(alignmentClass, alignCenterID);
            break;
        case 3:  // RIGHT
        case 5:  // END
            alignment = env->GetStaticObjectField(alignmentClass, alignOppositeID);
            break;
        case 1:  // LEFT
        case 4:  // START
        default:
            alignment = env->GetStaticObjectField(alignmentClass, alignNormalID);
            break;
    }
    return alignment;
}

// Helper: build a StaticLayout for the given paragraph key and width
// Skips rebuild if layout already exists with the same width (cache)
static void buildStaticLayout(JNIEnv* env, uintptr_t paragraphKey, float width) {
    // Check cache: if layout exists with same width, skip rebuild
    auto widthIt = paragraphLayoutWidths.find(paragraphKey);
    auto layoutIt = paragraphLayouts.find(paragraphKey);
    if (widthIt != paragraphLayoutWidths.end() && layoutIt != paragraphLayouts.end()
        && widthIt->second == width && layoutIt->second != nullptr) {
        return;  // Layout is still valid
    }

    // Clean up any existing layout
    if (layoutIt != paragraphLayouts.end()) {
        env->DeleteGlobalRef(layoutIt->second);
        paragraphLayouts.erase(layoutIt);
    }

    const std::string& text = paragraphTexts[paragraphKey];
    const TextStyles& style = paragraphStyles[paragraphKey];

    // Create TextPaint
    jobject textPaint = createTextPaint(env, style);

    // Create StaticLayout using Builder (API 23+)
    jclass builderClass = findClass("android/text/StaticLayout$Builder");
    jstring jText = env->NewStringUTF(text.c_str());
    jint start = 0;
    jint end = env->GetStringLength(jText);

    jmethodID obtainMethod = env->GetStaticMethodID(builderClass, "obtain",
        "(Ljava/lang/CharSequence;IILandroid/text/TextPaint;I)Landroid/text/StaticLayout$Builder;");
    jobject builder = env->CallStaticObjectMethod(builderClass, obtainMethod,
        jText, start, end, textPaint, (jint)width);

    // Set alignment
    jobject alignment = getAndroidAlignment(env, paragraphKey);
    jmethodID setAlignmentMethod = env->GetMethodID(builderClass, "setAlignment",
        "(Landroid/text/Layout$Alignment;)Landroid/text/StaticLayout$Builder;");
    env->CallObjectMethod(builder, setAlignmentMethod, alignment);

    // Set max lines if configured
    auto mlIt = paragraphMaxLines.find(paragraphKey);
    if (mlIt != paragraphMaxLines.end() && mlIt->second > 0) {
        jmethodID setMaxLinesMethod = env->GetMethodID(builderClass, "setMaxLines",
            "(I)Landroid/text/StaticLayout$Builder;");
        env->CallObjectMethod(builder, setMaxLinesMethod, (jint)mlIt->second);
    }

    // Build the layout
    jmethodID buildMethod = env->GetMethodID(builderClass, "build",
        "()Landroid/text/StaticLayout;");
    jobject layout = env->CallObjectMethod(builder, buildMethod);

    // Store as global ref
    paragraphLayouts[paragraphKey] = env->NewGlobalRef(layout);
    paragraphLayoutWidths[paragraphKey] = width;

    // Get line count for logging
    jclass layoutClass = findClass("android/text/Layout");
    jmethodID getLineCountMethod = env->GetMethodID(layoutClass, "getLineCount", "()I");
    jint lineCount = env->CallIntMethod(layout, getLineCountMethod);

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG,
        "buildStaticLayout: paragraph=%p width=%.1f textLen=%d lines=%d",
        (void*)toHandle(paragraphKey), width, (int)text.length(), lineCount);

    // Clean up local refs
    env->DeleteLocalRef(layout);
    env->DeleteLocalRef(builder);
    env->DeleteLocalRef(alignment);
    env->DeleteLocalRef(jText);
    env->DeleteLocalRef(textPaint);
}

// Paragraph mock implementations

void deleteParagraph(KNativePointer handle) {
    uintptr_t key = fromHandle(handle);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "deleteParagraph: %p", (void*)handle);

    // Free StaticLayout global ref
    auto layoutIt = paragraphLayouts.find(key);
    if (layoutIt != paragraphLayouts.end()) {
        JNIEnv* env = getEnv();
        if (layoutIt->second != nullptr) {
            env->DeleteGlobalRef(layoutIt->second);
        }
        paragraphLayouts.erase(layoutIt);
    }

    // Clean up all maps for this paragraph
    paragraphLayoutWidths.erase(key);
    paragraphAlignments.erase(key);
    paragraphMaxLines.erase(key);
    paragraphTexts.erase(key);
    paragraphStyles.erase(key);
}

KNativePointer impl_paragraph_Paragraph_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteParagraph);
}
KOALA_INTEROP_DIRECT_0(paragraph_Paragraph_GetFinalizer, KNativePointer)

void impl_paragraph_Paragraph_Layout(KNativePointer pPtr, KFloat width) {
    uintptr_t key = fromHandle(pPtr);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_Layout: %p width=%f", (void*)pPtr, width);

    JNIEnv* env = getEnv();
    buildStaticLayout(env, key, width);
}
KOALA_INTEROP_DIRECT_V2(paragraph_Paragraph_Layout, KNativePointer, KFloat)

void impl_paragraph_Paragraph_Paint(KNativePointer pPtr, KNativePointer canvasPtr, KFloat x, KFloat y) {
    uintptr_t key = fromHandle(pPtr);
    const std::string& text = paragraphTexts[key];
    const TextStyles& style = paragraphStyles[key];

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_Paint: %p canvas=%p x=%f y=%f text=\"%s\" color=0x%x size=%.1f",
        (void*)pPtr, (void*)canvasPtr, x, y, text.c_str(), style.color, style.fontSize);

    if (text.empty()) {
        return;
    }

    JNIEnv* env = getEnv();

    // Ensure layout exists - auto-layout with large width if Layout() wasn't called
    auto layoutIt = paragraphLayouts.find(key);
    if (layoutIt == paragraphLayouts.end()) {
        buildStaticLayout(env, key, 10000.0f);
        layoutIt = paragraphLayouts.find(key);
    }

    if (layoutIt == paragraphLayouts.end() || layoutIt->second == nullptr) {
        __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, "Paragraph_Paint: no layout for %p", (void*)pPtr);
        return;
    }

    jobject layout = layoutIt->second;
    jobject canvas = reinterpret_cast<jobject>(canvasPtr);

    // Get line count from StaticLayout
    jclass layoutClass = findClass("android/text/Layout");
    jmethodID getLineCountMethod = env->GetMethodID(layoutClass, "getLineCount", "()I");
    jmethodID getLineStartMethod = env->GetMethodID(layoutClass, "getLineStart", "(I)I");
    jmethodID getLineEndMethod = env->GetMethodID(layoutClass, "getLineEnd", "(I)I");
    jmethodID getLineBaselineMethod = env->GetMethodID(layoutClass, "getLineBaseline", "(I)I");
    jmethodID getLineLeftMethod = env->GetMethodID(layoutClass, "getLineLeft", "(I)F");
    jint lineCount = env->CallIntMethod(layout, getLineCountMethod);

    // Create a Paint for drawing (use standard Paint, not TextPaint)
    jclass paintClass = findClass("android/graphics/Paint");
    jmethodID paintConstructor = env->GetMethodID(paintClass, "<init>", "()V");
    jobject paintObj = env->NewObject(paintClass, paintConstructor);

    jmethodID setAntiAlias = env->GetMethodID(paintClass, "setAntiAlias", "(Z)V");
    env->CallVoidMethod(paintObj, setAntiAlias, JNI_TRUE);

    jmethodID setColor = env->GetMethodID(paintClass, "setColor", "(I)V");
    env->CallVoidMethod(paintObj, setColor, style.color);

    jmethodID setTextSize = env->GetMethodID(paintClass, "setTextSize", "(F)V");
    env->CallVoidMethod(paintObj, setTextSize, style.fontSize);

    // Set typeface
    jmethodID setTypeface = env->GetMethodID(paintClass, "setTypeface",
        "(Landroid/graphics/Typeface;)Landroid/graphics/Typeface;");
    jclass typefaceClass = findClass("android/graphics/Typeface");
    jmethodID defaultTypeface = env->GetStaticMethodID(typefaceClass, "defaultFromStyle",
        "(I)Landroid/graphics/Typeface;");
    int androidStyle = 0;
    if (style.fontWeight >= 700) androidStyle = 1;
    if (style.fontStyle != 0) androidStyle |= 2;
    jobject typefaceObj = env->CallStaticObjectMethod(typefaceClass, defaultTypeface, androidStyle);
    if (typefaceObj != nullptr) {
        env->CallObjectMethod(paintObj, setTypeface, typefaceObj);
        env->DeleteLocalRef(typefaceObj);
    }

    // Get drawText method
    jmethodID drawTextMethod = env->GetMethodID(findClass("android/graphics/Canvas"), "drawText",
        "(Ljava/lang/String;IIFFLandroid/graphics/Paint;)V");

    // Draw each line individually using drawText
    jstring jText = env->NewStringUTF(text.c_str());
    for (jint i = 0; i < lineCount; i++) {
        jint lineStart = env->CallIntMethod(layout, getLineStartMethod, i);
        jint lineEnd = env->CallIntMethod(layout, getLineEndMethod, i);
        jint baseline = env->CallIntMethod(layout, getLineBaselineMethod, i);
        jfloat lineLeft = env->CallFloatMethod(layout, getLineLeftMethod, i);

        if (env->ExceptionCheck()) {
            env->ExceptionDescribe();
            env->ExceptionClear();
            __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
                "Paragraph_Paint: Exception getting line info for line %d", i);
            break;
        }

        __android_log_print(ANDROID_LOG_DEBUG, LOG_TAG,
            "Paragraph_Paint: line %d [%d,%d] x=%.1f y=%.1f",
            i, lineStart, lineEnd, x + lineLeft, y + baseline);

        env->CallVoidMethod(canvas, drawTextMethod,
            jText, lineStart, lineEnd,
            static_cast<jfloat>(x + lineLeft), static_cast<jfloat>(y + baseline),
            paintObj);

        if (env->ExceptionCheck()) {
            env->ExceptionDescribe();
            env->ExceptionClear();
            __android_log_print(ANDROID_LOG_ERROR, LOG_TAG,
                "Paragraph_Paint: Exception during drawText for line %d", i);
            break;
        }
    }

    env->DeleteLocalRef(jText);
    env->DeleteLocalRef(paintObj);
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_Paint, KNativePointer, KNativePointer, KFloat, KFloat)

// Helper: ensure layout exists for measurement, returns layout jobject or nullptr
static jobject ensureLayoutForMeasurement(JNIEnv* env, uintptr_t key) {
    auto layoutIt = paragraphLayouts.find(key);
    if (layoutIt != paragraphLayouts.end() && layoutIt->second != nullptr) {
        return layoutIt->second;
    }
    // Auto-layout with large width if Layout() wasn't called
    buildStaticLayout(env, key, 10000.0f);
    layoutIt = paragraphLayouts.find(key);
    if (layoutIt != paragraphLayouts.end()) {
        return layoutIt->second;
    }
    return nullptr;
}

KReturnArray<KFloat> impl_paragraph_Paragraph_GetRectsForRange(KNativePointer parPtr, KInt start, KInt end,
                                                                  KInt rectHeightStyle, KInt rectWidthStyle) {
    uintptr_t key = fromHandle(parPtr);
    JNIEnv* env = getEnv();
    jobject layout = ensureLayoutForMeasurement(env, key);

    if (!layout) {
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "GetRectsForRange: %p no layout", (void*)parPtr);
        KFloat* data = new KFloat[1];
        data[0] = 0;
        return {.data=data, .length=1, .release=[](auto ptr) { delete[] ptr; }};
    }

    jclass layoutClass = findClass("android/text/Layout");
    jmethodID getLineCountMethod = env->GetMethodID(layoutClass, "getLineCount", "()I");
    jmethodID getLineTopMethod = env->GetMethodID(layoutClass, "getLineTop", "(I)I");
    jmethodID getLineBottomMethod = env->GetMethodID(layoutClass, "getLineBottom", "(I)I");
    jmethodID getLineStartMethod = env->GetMethodID(layoutClass, "getLineStart", "(I)I");
    jmethodID getLineEndMethod = env->GetMethodID(layoutClass, "getLineEnd", "(I)I");
    jmethodID getLineLeftMethod = env->GetMethodID(layoutClass, "getLineLeft", "(I)F");
    jmethodID getLineRightMethod = env->GetMethodID(layoutClass, "getLineRight", "(I)F");
    jmethodID getPrimaryHorizontalMethod = env->GetMethodID(layoutClass, "getPrimaryHorizontal", "(I)F");

    jint lineCount = env->CallIntMethod(layout, getLineCountMethod);

    // Count lines that overlap with the requested range
    int numRects = 0;
    for (jint i = 0; i < lineCount; i++) {
        jint lineStart = env->CallIntMethod(layout, getLineStartMethod, i);
        jint lineEnd = env->CallIntMethod(layout, getLineEndMethod, i);
        if (lineEnd > start && lineStart < end) {
            numRects++;
        }
    }

    // Format: [count, left1, top1, right1, bottom1, dir1, left2, ...]
    // Total size = 1 + numRects * 5
    int numFloats = 1 + numRects * 5;
    KFloat* data = new KFloat[numFloats];
    data[0] = static_cast<KFloat>(numRects);
    int idx = 1;

    for (jint i = 0; i < lineCount; i++) {
        jint lineStart = env->CallIntMethod(layout, getLineStartMethod, i);
        jint lineEnd = env->CallIntMethod(layout, getLineEndMethod, i);

        if (lineEnd > start && lineStart < end) {
            jint rangeStart = std::max(lineStart, start);
            jint rangeEnd = std::min(lineEnd, end);

            jfloat left = env->CallFloatMethod(layout, getPrimaryHorizontalMethod, rangeStart);
            jfloat right;
            if (rangeEnd >= lineEnd) {
                // Use line right for end of line
                right = env->CallFloatMethod(layout, getLineRightMethod, i);
            } else {
                right = env->CallFloatMethod(layout, getPrimaryHorizontalMethod, rangeEnd);
            }
            jint top = env->CallIntMethod(layout, getLineTopMethod, i);
            jint bottom = env->CallIntMethod(layout, getLineBottomMethod, i);

            data[idx++] = left;
            data[idx++] = static_cast<KFloat>(top);
            data[idx++] = right;
            data[idx++] = static_cast<KFloat>(bottom);
            data[idx++] = 1.0f;  // direction = LTR
        }
    }

    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "GetRectsForRange: %p [%d,%d] -> %d rects",
        (void*)parPtr, start, end, numRects);

    return {.data=data, .length=static_cast<size_t>(numFloats), .release=[](auto ptr) { delete[] ptr; }};
}
KOALA_INTEROP_5(paragraph_Paragraph_GetRectsForRange, KReturnArray<KFloat>, KNativePointer, KInt, KInt, KInt, KInt)

KFloat impl_paragraph_Paragraph_GetHeight(KNativePointer pPtr) {
    uintptr_t key = fromHandle(pPtr);
    JNIEnv* env = getEnv();
    jobject layout = ensureLayoutForMeasurement(env, key);
    if (layout) {
        jclass layoutClass = findClass("android/text/Layout");
        jmethodID getHeightMethod = env->GetMethodID(layoutClass, "getHeight", "()I");
        jint height = env->CallIntMethod(layout, getHeightMethod);
        __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetHeight: %p -> %d", (void*)pPtr, height);
        return (KFloat)height;
    }
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetHeight: %p -> 20.0 (fallback)", (void*)pPtr);
    return 20.0f;
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetHeight, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetMaxWidth(KNativePointer pPtr) {
    uintptr_t key = fromHandle(pPtr);
    auto it = paragraphLayoutWidths.find(key);
    if (it != paragraphLayoutWidths.end()) {
        __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetMaxWidth: %p -> %f", (void*)pPtr, it->second);
        return it->second;
    }
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetMaxWidth: %p -> 0.0 (no layout)", (void*)pPtr);
    return 0.0f;
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetMaxWidth, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetMinIntrinsicWidth(KNativePointer pPtr) {
    uintptr_t key = fromHandle(pPtr);
    const std::string& text = paragraphTexts[key];
    const TextStyles& style = paragraphStyles[key];
    JNIEnv* env = getEnv();
    jobject textPaint = createTextPaint(env, style);
    jclass paintClass = findClass("android/graphics/Paint");
    jmethodID measureTextMethod = env->GetMethodID(paintClass, "measureText", "(Ljava/lang/String;)F");
    jstring jText = env->NewStringUTF(text.c_str());
    jfloat measured = env->CallFloatMethod(textPaint, measureTextMethod, jText);
    env->DeleteLocalRef(jText);
    env->DeleteLocalRef(textPaint);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetMinIntrinsicWidth: %p -> %f", (void*)pPtr, measured);
    return measured;
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetMinIntrinsicWidth, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetMaxIntrinsicWidth(KNativePointer pPtr) {
    // For now, max intrinsic width equals min intrinsic width (single-line width)
    return impl_paragraph_Paragraph_GetMinIntrinsicWidth(pPtr);
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetMaxIntrinsicWidth, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetAlphabeticBaseline(KNativePointer pPtr) {
    uintptr_t key = fromHandle(pPtr);
    JNIEnv* env = getEnv();
    jobject layout = ensureLayoutForMeasurement(env, key);
    if (layout) {
        jclass layoutClass = findClass("android/text/Layout");
        // getLineBaseline(0) returns the baseline of the first line
        jmethodID getLineBaselineMethod = env->GetMethodID(layoutClass, "getLineBaseline", "(I)I");
        jint baseline = env->CallIntMethod(layout, getLineBaselineMethod, 0);
        __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetAlphabeticBaseline: %p -> %d", (void*)pPtr, baseline);
        return (KFloat)baseline;
    }
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetAlphabeticBaseline: %p -> 16.0 (fallback)", (void*)pPtr);
    return 16.0f;
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetAlphabeticBaseline, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetIdeographicBaseline(KNativePointer pPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetIdeographicBaseline: %p -> 14.0", (void*)pPtr);
    return 14.0f;
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetIdeographicBaseline, KFloat, KNativePointer)

KFloat impl_paragraph_Paragraph_GetLongestLine(KNativePointer pPtr) {
    uintptr_t key = fromHandle(pPtr);
    JNIEnv* env = getEnv();
    jobject layout = ensureLayoutForMeasurement(env, key);
    if (layout) {
        jclass layoutClass = findClass("android/text/Layout");
        jmethodID getLineCountMethod = env->GetMethodID(layoutClass, "getLineCount", "()I");
        jmethodID getLineWidthMethod = env->GetMethodID(layoutClass, "getLineWidth", "(I)F");
        jint lineCount = env->CallIntMethod(layout, getLineCountMethod);
        float maxWidth = 0.0f;
        for (jint i = 0; i < lineCount; i++) {
            jfloat lineWidth = env->CallFloatMethod(layout, getLineWidthMethod, i);
            if (lineWidth > maxWidth) maxWidth = lineWidth;
        }
        __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetLongestLine: %p -> %f (%d lines)", (void*)pPtr, maxWidth, lineCount);
        return maxWidth;
    }
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetLongestLine: %p -> 100.0 (fallback)", (void*)pPtr);
    return 100.0f;
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetLongestLine, KFloat, KNativePointer)

KBoolean impl_paragraph_Paragraph_GetDidExceedMaxLines(KNativePointer pPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetDidExceedMaxLines: %p -> false", (void*)pPtr);
    return 0; // false
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetDidExceedMaxLines, KBoolean, KNativePointer)

KBoolean impl_paragraph_Paragraph_GetMeasured(KNativePointer pPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetMeasured: %p -> true", (void*)pPtr);
    return 1; // true
}
KOALA_INTEROP_1(paragraph_Paragraph_GetMeasured, KBoolean, KNativePointer)

KInt impl_paragraph_Paragraph_GetUnresolvedGlyphsCount(KNativePointer pPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetUnresolvedGlyphsCount: %p -> 0", (void*)pPtr);
    return 0;
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetUnresolvedGlyphsCount, KInt, KNativePointer)

KInt impl_paragraph_Paragraph_GetLineNumber(KNativePointer pPtr) {
    uintptr_t key = fromHandle(pPtr);
    JNIEnv* env = getEnv();
    jobject layout = ensureLayoutForMeasurement(env, key);
    if (layout) {
        jclass layoutClass = findClass("android/text/Layout");
        jmethodID getLineCountMethod = env->GetMethodID(layoutClass, "getLineCount", "()I");
        jint lineCount = env->CallIntMethod(layout, getLineCountMethod);
        __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetLineNumber: %p -> %d", (void*)pPtr, lineCount);
        return lineCount;
    }
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetLineNumber: %p -> 0 (fallback)", (void*)pPtr);
    return 0;
}
KOALA_INTEROP_DIRECT_1(paragraph_Paragraph_GetLineNumber, KInt, KNativePointer)

void impl_paragraph_Paragraph_MarkDirty(KNativePointer pPtr) {
    uintptr_t key = fromHandle(pPtr);
    // Invalidate layout cache so it rebuilds on next Layout() call
    paragraphLayoutWidths.erase(key);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_MarkDirty: %p", (void*)pPtr);
}
KOALA_INTEROP_DIRECT_V1(paragraph_Paragraph_MarkDirty, KNativePointer)

void impl_paragraph_Paragraph_UpdateAlignment(KNativePointer pPtr, KInt textAlignment) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_UpdateAlignment: %p <- %d", (void*)pPtr, textAlignment);
}
KOALA_INTEROP_DIRECT_V2(paragraph_Paragraph_UpdateAlignment, KNativePointer, KInt)

void impl_paragraph_Paragraph_UpdateFontSize(KNativePointer pPtr, KInt from, KInt to, KFloat fontSize) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_UpdateFontSize: %p from=%d to=%d size=%f", (void*)pPtr, from, to, fontSize);
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_UpdateFontSize, KNativePointer, KInt, KInt, KFloat)

void impl_paragraph_Paragraph_UpdateForegroundPaint(KNativePointer pPtr, KInt from, KInt to, KNativePointer paint) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_UpdateForegroundPaint: %p from=%d to=%d paint=%p", (void*)pPtr, from, to, (void*)paint);
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_UpdateForegroundPaint, KNativePointer, KInt, KInt, KNativePointer)

void impl_paragraph_Paragraph_UpdateBackgroundPaint(KNativePointer pPtr, KInt from, KInt to, KNativePointer paint) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_UpdateBackgroundPaint: %p from=%d to=%d paint=%p", (void*)pPtr, from, to, (void*)paint);
}
KOALA_INTEROP_DIRECT_V4(paragraph_Paragraph_UpdateBackgroundPaint, KNativePointer, KInt, KInt, KNativePointer)

KInt impl_paragraph_Paragraph_GetGlyphPositionAtCoordinate(KNativePointer pPtr, KFloat dx, KFloat dy) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetGlyphPositionAtCoordinate: %p dx=%f dy=%f -> 0", (void*)pPtr, dx, dy);
    return 0;
}
KOALA_INTEROP_DIRECT_3(paragraph_Paragraph_GetGlyphPositionAtCoordinate, KInt, KNativePointer, KFloat, KFloat)

void impl_paragraph_Paragraph_GetWordBoundary(KNativePointer pPtr, KInt offset, KInt returnBuffer[2]) {
    returnBuffer[0] = 0;
    returnBuffer[1] = 0;
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Paragraph_GetWordBoundary: %p offset=%d -> [0, 0]", (void*)pPtr, offset);
}
KOALA_INTEROP_V3(paragraph_Paragraph_GetWordBoundary, KNativePointer, KInt, KInt*)

// ParagraphCache mock implementations

void deleteParagraphCache(KNativePointer handle) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "deleteParagraphCache: %p", (void*)handle);
}

KNativePointer impl_paragraph_ParagraphCache_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteParagraphCache);
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphCache_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_ParagraphCache_Make() {
    KNativePointer handle = toHandle(nextParagraphCacheHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphCache_Make: %p", (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_0(paragraph_ParagraphCache_Make, KNativePointer)

void impl_paragraph_ParagraphCache_SetEnabled(KNativePointer pcPtr, KBoolean enabled) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphCache_SetEnabled: %p <- %d", (void*)pcPtr, enabled);
}
KOALA_INTEROP_DIRECT_V2(paragraph_ParagraphCache_SetEnabled, KNativePointer, KBoolean)

KInt impl_paragraph_ParagraphCache_GetCount(KNativePointer pcPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphCache_GetCount: %p -> 0", (void*)pcPtr);
    return 0;
}
KOALA_INTEROP_DIRECT_1(paragraph_ParagraphCache_GetCount, KInt, KNativePointer)

void impl_paragraph_ParagraphCache_Abandon(KNativePointer pcPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphCache_Abandon: %p", (void*)pcPtr);
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphCache_Abandon, KNativePointer)

void impl_paragraph_ParagraphCache_Reset(KNativePointer pcPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphCache_Reset: %p", (void*)pcPtr);
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphCache_Reset, KNativePointer)

KBoolean impl_paragraph_ParagraphCache_UpdateParagraph(KNativePointer pcPtr, KNativePointer pPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphCache_UpdateParagraph: %p %p -> true", (void*)pcPtr, (void*)pPtr);
    return 1; // true
}
KOALA_INTEROP_DIRECT_2(paragraph_ParagraphCache_UpdateParagraph, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_paragraph_ParagraphCache_FindParagraph(KNativePointer pcPtr, KNativePointer pPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphCache_FindParagraph: %p %p -> false", (void*)pcPtr, (void*)pPtr);
    return 0; // false
}
KOALA_INTEROP_DIRECT_2(paragraph_ParagraphCache_FindParagraph, KBoolean, KNativePointer, KNativePointer)

void impl_paragraph_ParagraphCache_PrintStatistics(KNativePointer pcPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "ParagraphCache_PrintStatistics: %p", (void*)pcPtr);
}
KOALA_INTEROP_DIRECT_V1(paragraph_ParagraphCache_PrintStatistics, KNativePointer)

// TypefaceFontProvider mock implementations

static uintptr_t nextTypefaceFontProviderHandle = 7000;

void deleteTypefaceFontProvider(KNativePointer handle) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "deleteTypefaceFontProvider: %p", (void*)handle);
}

KNativePointer impl_paragraph_TypefaceFontProvider_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteTypefaceFontProvider);
}
KOALA_INTEROP_DIRECT_0(paragraph_TypefaceFontProvider_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_TypefaceFontProvider_Make() {
    KNativePointer handle = toHandle(nextTypefaceFontProviderHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "TypefaceFontProvider_Make: %p", (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_0(paragraph_TypefaceFontProvider_Make, KNativePointer)

void impl_paragraph_TypefaceFontProvider_RegisterTypeface(KNativePointer tfpPtr, KNativePointer typefacePtr, const KStringPtr& alias) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "TypefaceFontProvider_RegisterTypeface: %p typeface=%p alias=\"%s\"",
        (void*)tfpPtr, (void*)typefacePtr, alias.c_str());
}
KOALA_INTEROP_V3(paragraph_TypefaceFontProvider_RegisterTypeface, KNativePointer, KNativePointer, KStringPtr)

// FontCollection mock implementations

static uintptr_t nextFontCollectionHandle = 8000;

void deleteFontCollection(KNativePointer handle) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "deleteFontCollection: %p", (void*)handle);
}

KNativePointer impl_paragraph_FontCollection_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteFontCollection);
}
KOALA_INTEROP_DIRECT_0(paragraph_FontCollection_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_FontCollection_Make() {
    KNativePointer handle = toHandle(nextFontCollectionHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_Make: %p", (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_0(paragraph_FontCollection_Make, KNativePointer)

KInt impl_paragraph_FontCollection_GetFontManagersCount(KNativePointer fcPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_GetFontManagersCount: %p -> 0", (void*)fcPtr);
    return 0;
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_GetFontManagersCount, KInt, KNativePointer)

KNativePointer impl_paragraph_FontCollection_GetFallbackManager(KNativePointer fcPtr) {
    KNativePointer handle = toHandle(nextParagraphCacheHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_GetFallbackManager: %p -> %p", (void*)fcPtr, (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_GetFallbackManager, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetEnableFallback(KNativePointer fcPtr, KBoolean enabled) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_SetEnableFallback: %p <- %d", (void*)fcPtr, enabled);
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetEnableFallback, KNativePointer, KBoolean)

KNativePointer impl_paragraph_FontCollection_GetParagraphCache(KNativePointer fcPtr) {
    KNativePointer handle = toHandle(nextParagraphCacheHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_GetParagraphCache: %p -> %p", (void*)fcPtr, (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_GetParagraphCache, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_ClearCaches(KNativePointer fcPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_ClearCaches: %p", (void*)fcPtr);
}
KOALA_INTEROP_DIRECT_V1(paragraph_FontCollection_ClearCaches, KNativePointer)

void impl_paragraph_FontCollection_SetAssetFontManager(KNativePointer fcPtr, KNativePointer fmPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_SetAssetFontManager: %p fm=%p", (void*)fcPtr, (void*)fmPtr);
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetAssetFontManager, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetDynamicFontManager(KNativePointer fcPtr, KNativePointer fmPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_SetDynamicFontManager: %p fm=%p", (void*)fcPtr, (void*)fmPtr);
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetDynamicFontManager, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetTestFontManager(KNativePointer fcPtr, KNativePointer fmPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_SetTestFontManager: %p fm=%p", (void*)fcPtr, (void*)fmPtr);
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetTestFontManager, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetDefaultFontManager(KNativePointer fcPtr, KNativePointer fmPtr, const KStringPtr& defaultFamilyName) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_SetDefaultFontManager: %p fm=%p family=\"%s\"",
        (void*)fcPtr, (void*)fmPtr, defaultFamilyName.c_str());
}
KOALA_INTEROP_V3(paragraph_FontCollection_SetDefaultFontManager, KNativePointer, KNativePointer, KStringPtr)

void impl_paragraph_FontCollection_SetDefaultFontManager_(KNativePointer fcPtr, KNativePointer fmPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_SetDefaultFontManager_: %p fm=%p", (void*)fcPtr, (void*)fmPtr);
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetDefaultFontManager_, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_FontCollection_DefaultFallbackChar(KNativePointer fcPtr, KInt unicode, KInt fontStyle[4], const KStringPtr& locale) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_DefaultFallbackChar: %p unicode=%d locale=\"%s\" -> nullptr",
        (void*)fcPtr, unicode, locale.c_str());
    return 0; // nullptr
}
KOALA_INTEROP_4(paragraph_FontCollection_DefaultFallbackChar, KNativePointer, KNativePointer, KInt, KInt*, KStringPtr)

KNativePointer impl_paragraph_FontCollection_DefaultFallback(KNativePointer fcPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontCollection_DefaultFallback: %p -> nullptr", (void*)fcPtr);
    return 0; // nullptr
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_DefaultFallback, KNativePointer, KNativePointer)

// TODO: Implement these functions that return arrays in a future stage:
// - paragraph_Paragraph_GetRectsForPlaceholders (returns ValueArray<float>)
// - paragraph_Paragraph_GetLineMetrics (returns ValueArray<pointer>)
// - paragraph_Paragraph_GetRectsForRange (returns ValueArray<float>)
// - paragraph_FontCollection_FindTypefaces (returns ValueArray<pointer>)
// - FontMgr_GetFamilyNames (returns Array<String>)
// - FontMgr_MatchFamilyStyleCharacter (has bcp47: Array<String> parameter)
// - Typeface_GetVariations (returns ValueArray<int>)
// - Typeface_GetVariationAxes (returns ValueArray<float>)
// - Typeface_GetFontFamilies (returns Array<String>)
// - Typeface_GetUTF32Glyphs (returns ArrayBuffer)
// - Typeface_GetStringGlyphs (returns ArrayBuffer)
// - Typeface_GetTableTags (returns ArrayBuffer)
// - Typeface_GetKerningPairAdjustments (returns ArrayBuffer)

