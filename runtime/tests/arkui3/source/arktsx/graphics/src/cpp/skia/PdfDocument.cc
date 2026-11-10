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

#include "SkDocument.h"
#include "docs/SkPDFDocument.h"
#include "docs/SkPDFJpegHelpers.h"
#include "SkStream.h"

#include "graphics-interop.h"

/**
 * SkDocument does not own the SkWStream it writes into, so the two are held
 * together in one native holder. The document is closed (which flushes and
 * finalizes the PDF to the stream) before the bytes are detached in finish().
 */
struct PdfDocumentNative {
    SkDynamicMemoryWStream stream;
    sk_sp<SkDocument> document;
    // Borrowed page canvas between beginPage() and endPage(); tracked so its
    // registered handle can be invalidated the moment it dies.
    SkCanvas* pageCanvas = nullptr;
};

// The page canvas dies with endPage() — unregister the borrowed handle so a
// retained ArkTS reference fails the pointer lookup instead of using freed
// memory on a later call.
static void invalidatePageCanvas(PdfDocumentNative* native) {
    if (native->pageCanvas != nullptr) {
        graphics_unregister_ptr(native->pageCanvas);
        native->pageCanvas = nullptr;
    }
}

static void deletePdfDocument(PdfDocumentNative* native) {
    // An open page dies with the document; drop its borrowed handle first.
    invalidatePageCanvas(native);
    graphics_unregister_ptr(native);
    delete native;
}

KNativePointer impl_PdfDocument_GetFinalizer() {
    return fnPtr<PdfDocumentNative>(&deletePdfDocument);
}
KOALA_INTEROP_DIRECT_0(PdfDocument_GetFinalizer, KNativePointer)

KNativePointer impl_PdfDocument_Make(const KStringPtr& title) {
    auto* native = new PdfDocumentNative();
    // PDF embedding stores images as JPEG/Flate and requires a JPEG codec;
    // wire Skia's codec in so image slides embed compactly rather than abort.
    SkPDF::Metadata metadata = SkPDF::JPEG::MetadataWithCallbacks();
    metadata.fTitle = title.c_str();
    native->document = SkPDF::MakeDocument(&native->stream, metadata);
    if (native->document == nullptr) {
        delete native;
        return nullptr;
    }
    return graphics_register_ptr(native);
}
KOALA_INTEROP_1(PdfDocument_Make, KNativePointer, KStringPtr)

KNativePointer impl_PdfDocument_BeginPage(KNativePointer ptr, KFloat width, KFloat height) {
    auto* native = graphics_ptr<PdfDocumentNative>(ptr);
    // Borrowed page canvas: owned by the document, valid until endPage().
    auto* canvas = native->document->beginPage(width, height);
    native->pageCanvas = canvas;
    return graphics_register_ptr(canvas);
}
KOALA_INTEROP_DIRECT_3(PdfDocument_BeginPage, KNativePointer, KNativePointer, KFloat, KFloat)

void impl_PdfDocument_EndPage(KNativePointer ptr) {
    auto* native = graphics_ptr<PdfDocumentNative>(ptr);
    invalidatePageCanvas(native);
    native->document->endPage();
}
KOALA_INTEROP_DIRECT_V1(PdfDocument_EndPage, KNativePointer)

KNativePointer impl_PdfDocument_Finish(KNativePointer ptr) {
    auto* native = graphics_ptr<PdfDocumentNative>(ptr);
    // close() finalizes any open page too, so its canvas handle must go first.
    invalidatePageCanvas(native);
    // Flush + finalize the PDF into the memory stream, then hand out the bytes.
    native->document->close();
    auto data = native->stream.detachAsData();
    return graphics_register_existing_refptr(data.release());
}
KOALA_INTEROP_DIRECT_1(PdfDocument_Finish, KNativePointer, KNativePointer)
