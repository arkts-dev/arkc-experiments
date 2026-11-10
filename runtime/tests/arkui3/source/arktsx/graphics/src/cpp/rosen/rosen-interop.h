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

#ifndef ROSEN_INTEROP_H
#define ROSEN_INTEROP_H

#include <string>
#include <vector>
#include <memory>
#include <cassert>

#include <native_drawing/drawing_types.h>
#include <native_drawing/drawing_canvas.h>
#include <native_drawing/drawing_pen.h>
#include <native_drawing/drawing_brush.h>
#include <native_drawing/drawing_path.h>
#include <native_drawing/drawing_bitmap.h>
#include <native_drawing/drawing_surface.h>
#include <native_drawing/drawing_matrix.h>
#include <native_drawing/drawing_rect.h>
#include <native_drawing/drawing_round_rect.h>
#include <native_drawing/drawing_region.h>
#include <native_drawing/drawing_shader_effect.h>
#include <native_drawing/drawing_color_filter.h>
#include <native_drawing/drawing_image_filter.h>
#include <native_drawing/drawing_mask_filter.h>
#include <native_drawing/drawing_path_effect.h>
#include <native_drawing/drawing_filter.h>
#include <native_drawing/drawing_font.h>
#include <native_drawing/drawing_typeface.h>
#include <native_drawing/drawing_text_blob.h>
#include <native_drawing/drawing_font_mgr.h>
#include <native_drawing/drawing_gpu_context.h>
#include <native_drawing/drawing_image.h>
#include <native_drawing/drawing_color.h>
#include <native_drawing/drawing_record_cmd.h>
#include <native_drawing/drawing_memory_stream.h>
#include <native_drawing/drawing_sampling_options.h>
#include <native_drawing/drawing_shadow_layer.h>
#include <native_drawing/drawing_point.h>
#include <native_window/external_window.h>

#include <native_drawing/drawing_font_collection.h>
#include <native_drawing/drawing_text_typography.h>

#include "multimedia/image_framework/image/image_source_native.h"
#include "multimedia/image_framework/image/image_packer_native.h"
#include "multimedia/image_framework/image/pixelmap_native.h"
#include "multimedia/image_framework/image/image_common.h"

#include "koala-types.h"
#include "GraphicsCursor.h"
#include "common-interop.h"
#include "interop-logging.h"
#include "graphics-interop-utils.h"
#include "SerializerBase.h"
#include "redrawer-peer-base.h"
#include "redrawer-data-base.h"
#include "drawing-worker.h"

#include <native_drawing/drawing_error_code.h>

// Helper to convert KFloat[9] to a matrix (returns raw pointer, caller must destroy)
OH_Drawing_Matrix* rosenMatrix(KFloat* matrixArray);

// RAII wrapper for OH_Drawing_Matrix (since unique_ptr can't handle incomplete type)
struct RosenMatrixDeleter {
    void operator()(OH_Drawing_Matrix* m) const { if (m) OH_Drawing_MatrixDestroy(m); }
};
using RosenMatrixPtr = std::unique_ptr<OH_Drawing_Matrix, RosenMatrixDeleter>;

// Helper to convert KFloat[4] to a rect
OH_Drawing_Rect* rosenRect(KFloat left, KFloat top, KFloat right, KFloat bottom);

// Helper to convert KFloat[4] array to a rect
inline OH_Drawing_Rect* rosenRectFromPtr(KFloat* coords) {
    return OH_Drawing_RectCreate(coords[0], coords[1], coords[2], coords[3]);
}

// Helper: create OH_Drawing_Point2D
inline OH_Drawing_Point2D rosenPoint(float x, float y) {
    return {x, y};
}

// Forward declaration from RefCnt.cc
KNativePointer impl_RefCnt_getFinalizer();

// RedrawerData for Rosen — uses OH_Drawing types
struct RedrawerData : public RedrawerDataBase {
    OH_Drawing_GpuContext* gpuContext;
    OH_Drawing_Surface* surface;
    OH_Drawing_Canvas* canvas;
    OH_Drawing_Bitmap *bitmap;
    RosenMatrixPtr scaleMatrix;
    std::atomic<int> refCount{1};

    RedrawerData(KFloat scale, RedrawerPeerBase* peer, KNativePointer frame);
    ~RedrawerData();

    void ref() { refCount.fetch_add(1, std::memory_order_relaxed); }
    void unref() { if (refCount.fetch_sub(1, std::memory_order_acq_rel) == 1) delete this; }

    void abandon();
};

// Drawing pipeline for Rosen
void performDrawOperationSync(RedrawerData* data, OH_Drawing_RecordCmd* recordCmd);

struct RosenPaint {
    OH_Drawing_Pen* pen;
    OH_Drawing_Brush* brush;
    int style; // 0=fill, 1=stroke, 2=strokeAndFill

    RosenPaint();
    RosenPaint(OH_Drawing_Pen* pen, OH_Drawing_Brush* brush);
    ~RosenPaint();
};

RosenPaint* toRosenPaint(KNativePointer ptr);

namespace PlaceholderSpan {
    OH_Drawing_PlaceholderSpan make(const KFloat styleBuf[5]);
}

namespace Typography {
    struct TextBox {
        float left;
        float right;
        float top;
        float bottom;
        int direction; // 0 - RTL, 1 - LTR, no known system enums for this
    
        TextBox(float l, float r, float t, float b, int dir) : left(l), right(r), top(t), bottom(b), direction(dir) {}
    };

    KReturnArray<KFloat> convertTextBoxes(const std::vector<TextBox> &textBoxes);
    KReturnArray<KFloat> convertTextBoxes(OH_Drawing_TextBox* boxes);
    KReturnArray<KNativePointer> convertLineMetrics(OH_Drawing_LineMetrics* lineMetrics);
}

struct RosenData {
    void* data;
    size_t size;
    bool ownsMemory;

    RosenData(void* d, size_t s, bool own) : data(d), size(s), ownsMemory(own) {}

    ~RosenData() {
        if (ownsMemory && data) {
            free(data);
        }
    }

    const void* bytes() const { return data; }

    void* writable_data() { return data; }

    size_t getSize() const { return size; }

    bool equals(const RosenData* other) const {
        if (!other) return false;
        if (this == other) return true;
        if (size != other->size) return false;
        return memcmp(data, other->data, size) == 0;
    }
};

using ImagePtr = std::shared_ptr<OH_Drawing_Image>;

struct ImageDeleter
{
    void operator()(OH_Drawing_Image* image) const
    {
        OH_Drawing_ImageDestroy(image);
    }
};

#endif // ROSEN_INTEROP_H