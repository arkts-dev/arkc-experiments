# Rosen Drawing API: Architecture & OHOS Implementation Guide

## Overview

**Rosen** is OpenHarmony's rendering infrastructure. Its 2D graphics subsystem exposes a C API (`OH_Drawing_*`) that is structurally similar to Skia but uses different types and naming conventions. This document maps the current Skia-based `arktsx/graphics/src/cpp/` implementation to the Rosen Drawing NDK, enabling an alternative OHOS backend.

### Key References

| Resource | Location |
|----------|----------|
| Rosen Drawing NDK headers | `ohos_master/out/sdk/.../include/native_drawing/` |
| ACE engine Rosen integration | `ohos2/foundation/arkui/ace_engine/frameworks/core/common/rosen/` |
| Current Skia backend | `arktsx/graphics/src/cpp/` |
| Current OHOS platform layer | `arktsx/graphics/src/cpp/ohos/` |
| SDK native_window | `ohos_master/out/sdk/.../include/native_window/` |

---

## 1. Architecture Comparison

### Current (Skia-based)

```
ArkTS  -->  graphics-interop.cc  -->  Skia C++ API (SkCanvas, SkPaint, SkSurface...)
                     |
                     v
              Platform layer (GLFW / OHOS-EGL / Android / iOS / Headless)
                     |
                     v
              GPU (OpenGL ES / Vulkan / Metal)
```

- All native objects are Skia C++ types wrapped via a type-registry + pointer registration system
- `graphics-interop.cc` contains `KOALA_INTEROP_*` functions bridging ArkTS to native
- Platform layer manages EGL context, window surface, input events
- OHOS platform (`ohos/engine.cc`) uses EGL + XComponent for GPU surface

### Proposed (Rosen-based for OHOS)

```
ArkTS  -->  graphics-interop-rosen.cc  -->  Rosen Drawing C API (OH_Drawing_*)
                     |
                     v
              Rosen Platform layer (OH_Drawing_GpuContext + OH_Drawing_Surface)
                     |
                     v
              OH Native Window / Render Service
```

- Replace Skia C++ calls with Rosen Drawing C API calls
- Use `OH_Drawing_GpuContext` instead of `GrDirectContext`
- Use `OH_Drawing_Surface` instead of `SkSurface`
- Object lifecycle managed by `OH_Drawing_*Create/Destroy` pairs instead of `sk_sp<>`

---

## 2. Type Mapping: Skia → Rosen Drawing NDK

### Core Types

| Skia Type | Rosen Drawing Type | Notes |
|-----------|-------------------|-------|
| `SkCanvas` | `OH_Drawing_Canvas` | Same draw ops, attach pen/brush instead of passing SkPaint |
| `SkPaint` | `OH_Drawing_Pen` + `OH_Drawing_Brush` | Rosen splits stroke (Pen) and fill (Brush) into separate objects |
| `SkSurface` | `OH_Drawing_Surface` | Created via `OH_Drawing_SurfaceCreateFromGpuContext` |
| `GrDirectContext` | `OH_Drawing_GpuContext` | GPU context abstraction |
| `SkBitmap` | `OH_Drawing_Bitmap` | Pixel buffer for CPU rendering |
| `SkImage` | `OH_Drawing_Image` | Immutable pixel data |
| `SkPath` | `OH_Drawing_Path` | Vector shapes, same construction API |
| `SkMatrix` | `OH_Drawing_Matrix` | 3x3 transform matrix |
| `SkRect` | `OH_Drawing_Rect` | Axis-aligned rectangle |
| `SkRRect` | `OH_Drawing_RoundRect` | Rounded rectangle |
| `SkRegion` | `OH_Drawing_Region` | Geometric region for clipping |

### Paint/Styling

| Skia Type | Rosen Drawing Type | Notes |
|-----------|-------------------|-------|
| `SkPaint` (stroke) | `OH_Drawing_Pen` | Width, cap, join, miter, color, alpha |
| `SkPaint` (fill) | `OH_Drawing_Brush` | Color, alpha, anti-alias, shader |
| `SkShader` | `OH_Drawing_ShaderEffect` | Gradients, image shaders |
| `SkColorFilter` | `OH_Drawing_ColorFilter` | Color transformations |
| `SkImageFilter` | `OH_Drawing_ImageFilter` | Blur, lighting, compose |
| `SkMaskFilter` | `OH_Drawing_MaskFilter` | Blur mask, emboss |
| `SkPathEffect` | `OH_Drawing_PathEffect` | Dash, corner, compose |
| `SkBlendMode` | `OH_Drawing_BlendMode` | Compositing modes (same enum values) |
| `SkFilterQuality` | `OH_Drawing_SamplingOptions` | Sampling/filtering for image draw |
| `SkShadowBlurStyle` | `OH_Drawing_ShadowLayer` | Shadow drawing |
| — | `OH_Drawing_Filter` | Container for mask/color/image filters |

### Text

| Skia Type | Rosen Drawing Type | Notes |
|-----------|-------------------|-------|
| `SkFont` | `OH_Drawing_Font` | Font size, typeface, metrics |
| `SkTypeface` | `OH_Drawing_Typeface` | Font face data |
| `SkTextBlob` | `OH_Drawing_TextBlob` | Pre-shaped text runs |
| `SkTextBlobBuilder` | `OH_Drawing_TextBlobBuilder` | Text blob construction |
| `SkFontMgr` | `OH_Drawing_FontMgr` | Font family management |
| `SkFontStyleSet` | `OH_Drawing_FontStyleSet` | Font style enumeration |
| `SkTypefaceFontProvider` | — | No direct NDK equivalent; use `OH_Drawing_FontMgr` |
| `skia::textlayout::Paragraph` | `OH_Drawing_Typography` | Paragraph-level text layout and painting |
| `skia::textlayout::ParagraphBuilder` | `OH_Drawing_TypographyCreate` (handler) | Builder for typography objects |
| `skia::textlayout::ParagraphStyle` | `OH_Drawing_TypographyStyle` | Paragraph-level style (alignment, direction, max lines) |
| `skia::textlayout::TextStyle` | `OH_Drawing_TextStyle` | Text-level style (font, color, decoration, spacing) |
| `skia::textlayout::FontCollection` | `OH_Drawing_FontCollection` | Font collection for text layout |
| — | `OH_Drawing_TextLine` | Line-level text measurement (since API 18) |
| — | `OH_Drawing_Run` | Glyph run within a text line (since API 18) |

### Text / Paragraph API Mapping

The Rosen Drawing NDK provides a full paragraph-level text layout API under `OH_Drawing_Typography*`:
- Uses a **handler pattern** (`OH_Drawing_TypographyCreate` as builder) instead of Skia's `ParagraphBuilder`
- Same push/pop text style model: `OH_Drawing_TypographyHandlerPushTextStyle` / `PopTextStyle`
- Rich `OH_Drawing_TextStyle` with font families, decoration, spacing, foreground/background Pen/Brush
- `OH_Drawing_TypographyStyle` controls alignment, direction, max lines, break strategy, ellipsis
- Layout: `OH_Drawing_TypographyLayout(typography, maxWidth)`
- Paint: `OH_Drawing_TypographyPaint(typography, canvas, x, y)`
- Query metrics: `GetMaxWidth`, `GetHeight`, `GetLongestLine`, `GetMinIntrinsicWidth`, `GetMaxIntrinsicWidth`
- Hit testing: `GetGlyphPositionAtCoordinate`, `GetWordBoundary`, `GetRectsForRange`
- Line info: `GetLineCount`, `DidExceedMaxLines`
- API 18 additions: `OH_Drawing_TextLine` objects via `OH_Drawing_TypographyGetTextLines()` for per-line glyph runs, bounds, caret offsets

| Skia `Paragraph/ParagraphBuilder` method | Rosen `OH_Drawing_Typography*` equivalent |
|---|---|
| `ParagraphBuilder::create(style, fontCollection)` | `OH_Drawing_CreateTypographyHandler(style, fontCollection)` |
| `ParagraphBuilder::PushStyle(textStyle)` | `OH_Drawing_TypographyHandlerPushTextStyle(handler, textStyle)` |
| `ParagraphBuilder::AddText(text)` | `OH_Drawing_TypographyHandlerAddText(handler, text)` |
| `ParagraphBuilder::PopStyle()` | `OH_Drawing_TypographyHandlerPopTextStyle(handler)` |
| `ParagraphBuilder::Build()` | `OH_Drawing_CreateTypography(handler)` |
| `Paragraph::Layout(maxWidth)` | `OH_Drawing_TypographyLayout(typography, maxWidth)` |
| `Paragraph::Paint(canvas, x, y)` | `OH_Drawing_TypographyPaint(typography, canvas, x, y)` |
| `Paragraph::GetMaxWidth()` | `OH_Drawing_TypographyGetMaxWidth(typography)` |
| `Paragraph::GetHeight()` | `OH_Drawing_TypographyGetHeight(typography)` |
| `Paragraph::GetMinIntrinsicWidth()` | `OH_Drawing_TypographyGetMinIntrinsicWidth(typography)` |
| `Paragraph::GetMaxIntrinsicWidth()` | `OH_Drawing_TypographyGetMaxIntrinsicWidth(typography)` |
| `Paragraph::GetLongestLine()` | `OH_Drawing_TypographyGetLongestLine(typography)` |
| `Paragraph::DidExceedMaxLines()` | `OH_Drawing_TypographyDidExceedMaxLines(typography)` |
| `Paragraph::GetRectsForRange(...)` | `OH_Drawing_TypographyGetRectsForRange(typography, ...)` |
| `Paragraph::GetGlyphPositionAtCoordinate(x, y)` | `OH_Drawing_TypographyGetGlyphPositionAtCoordinate(typography, x, y)` |
| `Paragraph::GetWordBoundary(offset)` | `OH_Drawing_TypographyGetWordBoundary(typography, offset)` |
| `Paragraph::GetLineCount()` | `OH_Drawing_TypographyGetLineCount(typography)` |
| `Paragraph::AddPlaceholder(span)` | `OH_Drawing_TypographyHandlerAddPlaceholder(handler, span)` |
| `Paragraph::GetAlphabeticBaseline()` | `OH_Drawing_TypographyGetAlphabeticBaseline(typography)` |
| `Paragraph::GetIdeographicBaseline()` | `OH_Drawing_TypographyGetIdeographicBaseline(typography)` |
| `ParagraphStyle::SetAlignment(...)` | `OH_Drawing_SetTypographyTextAlign(style, ...)` |
| `ParagraphStyle::SetDirection(...)` | `OH_Drawing_SetTypographyTextDirection(style, ...)` |
| `ParagraphStyle::SetMaxLines(...)` | `OH_Drawing_SetTypographyTextMaxLines(style, ...)` |
| `TextStyle::SetColor(...)` | `OH_Drawing_SetTextStyleColor(style, ...)` |
| `TextStyle::SetFontSize(...)` | `OH_Drawing_SetTextStyleFontSize(style, ...)` |
| `TextStyle::SetFontFamilies(...)` | `OH_Drawing_SetTextStyleFontFamilies(style, ...)` |
| `TextStyle::SetDecorationStyle(...)` | `OH_Drawing_SetTextStyleDecorationStyle(style, ...)` |
| `TextStyle::SetLetterSpacing(...)` | `OH_Drawing_SetTextStyleLetterSpacing(style, ...)` |
| `TextStyle::SetWordSpacing(...)` | `OH_Drawing_SetTextStyleWordSpacing(style, ...)` |
| `TextStyle::SetForeground(...)` | `OH_Drawing_SetTextStyleForegroundPen(style, pen)` |
| `TextStyle::SetBackground(...)` | `OH_Drawing_SetTextStyleBackgroundBrush(style, brush)` |

### Geometry / Data

| Skia Type | Rosen Drawing Type | Notes |
|-----------|-------------------|-------|
| `SkPoint` | `OH_Drawing_Point` / `OH_Drawing_Point2D` | 2D coordinate |
| `SkPoint3` | `OH_Drawing_Point3D` | 3D coordinate (for shadows) |
| `SkData` | `OH_Drawing_MemoryStream` | Raw byte data |
| `SkColorType` | `OH_Drawing_ColorFormat` | Pixel format (RGBA_8888, BGRA_8888, etc.) |
| `SkAlphaType` | `OH_Drawing_AlphaFormat` | Opaque, Premul, Unpremul |
| `SkCodec` | — | No NDK equivalent; use framework image APIs |
| `SkPicture` | `OH_Drawing_RecordCmd` | Recorded drawing commands |
| `SkPictureRecorder` | `OH_Drawing_RecordCmdUtils` | Command recording |

### GPU / Backend

| Skia Type | Rosen Drawing Type | Notes |
|-----------|-------------------|-------|
| `GrDirectContext` | `OH_Drawing_GpuContext` | GPU rendering context |
| `GrBackendRenderTarget` | — | Not exposed; use `OH_Drawing_SurfaceCreateOnScreen` |
| `GrBackendSurface` | — | Not exposed |
| `sk_sp<SkSurface>` | `OH_Drawing_Surface*` | Managed by create/destroy |
| `SkImageInfo` | `OH_Drawing_Image_Info` | Width, height, colorFormat, alphaFormat |
| `SkBitmap::Allocator` | — | No NDK equivalent |

---

## 3. API Mapping: Skia Calls → Rosen Drawing Calls

### 3.1 Canvas Operations

#### Creation / Destruction

```c
// Skia
SkCanvas* canvas = surface->getCanvas();
// or: auto canvas = SkCanvas::MakeDirect(...);

// Rosen
OH_Drawing_Canvas* canvas = OH_Drawing_SurfaceGetCanvas(surface);
// or: OH_Drawing_Canvas* canvas = OH_Drawing_CanvasCreate();
void OH_Drawing_CanvasDestroy(OH_Drawing_Canvas*);
```

#### Drawing State (Pen/Brush instead of Paint)

```c
// Skia uses a single SkPaint passed per draw call
SkPaint paint;
paint.setColor(0xFF000000);
paint.setStyle(SkPaint::kFill_Style);
paint.setAntiAlias(true);
canvas->drawRect(rect, paint);

// Rosen uses attach/detach pattern with separate Pen and Brush
OH_Drawing_Brush* brush = OH_Drawing_BrushCreate();
OH_Drawing_BrushSetColor(brush, 0xFF000000);
OH_Drawing_BrushSetAntiAlias(brush, true);
OH_Drawing_CanvasAttachBrush(canvas, brush);
OH_Drawing_CanvasDrawRect(canvas, rect);
OH_Drawing_CanvasDetachBrush(canvas);
OH_Drawing_BrushDestroy(brush);

// For stroking:
OH_Drawing_Pen* pen = OH_Drawing_PenCreate();
OH_Drawing_PenSetColor(pen, 0xFF000000);
OH_Drawing_PenSetWidth(pen, 2.0f);
OH_Drawing_CanvasAttachPen(canvas, pen);
// draw...
OH_Drawing_CanvasDetachPen(canvas);
OH_Drawing_PenDestroy(pen);
```

#### Shape Drawing

| Skia | Rosen |
|------|-------|
| `canvas->drawLine(x1,y1,x2,y2,paint)` | `OH_Drawing_CanvasDrawLine(canvas, x1, y1, x2, y2)` |
| `canvas->drawRect(rect, paint)` | `OH_Drawing_CanvasDrawRect(canvas, rect)` |
| `canvas->drawCircle(cx,cy,r,paint)` | `OH_Drawing_CanvasDrawCircle(canvas, point, r)` |
| `canvas->drawOval(rect, paint)` | `OH_Drawing_CanvasDrawOval(canvas, rect)` |
| `canvas->drawArc(rect,start,sweep,paint)` | `OH_Drawing_CanvasDrawArc(canvas, rect, start, sweep)` |
| `canvas->drawRoundRect(rrect, paint)` | `OH_Drawing_CanvasDrawRoundRect(canvas, rrect)` |
| `canvas->drawPath(path, paint)` | `OH_Drawing_CanvasDrawPath(canvas, path)` |
| `canvas->drawBitmap(bm,x,y,paint)` | `OH_Drawing_CanvasDrawBitmap(canvas, bm, x, y)` |
| `canvas->drawBitmapRect(bm,src,dst,paint)` | `OH_Drawing_CanvasDrawBitmapRect(canvas, bm, src, dst, sampling)` |
| `canvas->drawImage(image,x,y,paint)` | `OH_Drawing_CanvasDrawImageRect(canvas, image, dst, sampling)` |
| `canvas->drawImageRect(image,src,dst,paint)` | `OH_Drawing_CanvasDrawImageRectWithSrc(canvas, image, src, dst, sampling, constraint)` |
| `canvas->drawTextBlob(blob,x,y,paint)` | `OH_Drawing_CanvasDrawTextBlob(canvas, blob, x, y)` |
| `canvas->drawPoints(mode,count,pts,paint)` | `OH_Drawing_CanvasDrawPoints(canvas, mode, count, pts)` |
| `canvas->drawColor(color, blendMode)` | `OH_Drawing_CanvasDrawColor(canvas, color, blendMode)` |
| `canvas->clear(color)` | `OH_Drawing_CanvasClear(canvas, color)` |
| `canvas->drawVertices(...)` | `OH_Drawing_CanvasDrawVertices(canvas, ...)` |
| `canvas->drawShadow(path,...)` | `OH_Drawing_CanvasDrawShadow(canvas, path, planeParams, ...)` |
| `canvas->drawPicture(picture)` | `OH_Drawing_CanvasDrawRecordCmd(canvas, recordCmd)` |

#### Transforms

| Skia | Rosen |
|------|-------|
| `canvas->translate(dx, dy)` | `OH_Drawing_CanvasTranslate(canvas, dx, dy)` |
| `canvas->scale(sx, sy)` | `OH_Drawing_CanvasScale(canvas, sx, sy)` |
| `canvas->rotate(deg, px, py)` | `OH_Drawing_CanvasRotate(canvas, deg, px, py)` |
| `canvas->concat(matrix)` | `OH_Drawing_CanvasConcatMatrix(canvas, matrix)` |
| `canvas->setMatrix(matrix)` | `OH_Drawing_CanvasSetMatrix(canvas, matrix)` |
| `canvas->resetMatrix()` | `OH_Drawing_CanvasResetMatrix(canvas)` |
| `canvas->getTotalMatrix()` | `OH_Drawing_CanvasGetTotalMatrix(canvas, matrix)` |

#### Clipping

| Skia | Rosen |
|------|-------|
| `canvas->clipRect(rect, op, aa)` | `OH_Drawing_CanvasClipRect(canvas, rect, op, aa)` |
| `canvas->clipRRect(rrect, op, aa)` | `OH_Drawing_CanvasClipRoundRect(canvas, rrect, op, aa)` |
| `canvas->clipPath(path, op, aa)` | `OH_Drawing_CanvasClipPath(canvas, path, op, aa)` |
| `canvas->clipRegion(region, op)` | `OH_Drawing_CanvasClipRegion(canvas, region, op)` |
| `canvas->getLocalClipBounds(rect)` | `OH_Drawing_CanvasGetLocalClipBounds(canvas, rect)` |
| `canvas->quickReject(path)` | `OH_Drawing_CanvasQuickRejectPath(canvas, path, &result)` |
| `canvas->quickReject(rect)` | `OH_Drawing_CanvasQuickRejectRect(canvas, rect, &result)` |

#### Save/Restore

| Skia | Rosen |
|------|-------|
| `canvas->save()` | `OH_Drawing_CanvasSave(canvas)` |
| `canvas->saveLayer(rect, paint)` | `OH_Drawing_CanvasSaveLayer(canvas, rect, brush)` |
| `canvas->restore()` | `OH_Drawing_CanvasRestore(canvas)` |
| `canvas->getSaveCount()` | `OH_Drawing_CanvasGetSaveCount(canvas)` |
| `canvas->restoreToCount(n)` | `OH_Drawing_CanvasRestoreToCount(canvas, n)` |

#### Pixel Readback

| Skia | Rosen |
|------|-------|
| `canvas->readPixels(info,pixels,rowBytes,srcX,srcY)` | `OH_Drawing_CanvasReadPixels(canvas, info, pixels, rowBytes, srcX, srcY)` |
| `canvas->readPixels(bitmap,srcX,srcY)` | `OH_Drawing_CanvasReadPixelsToBitmap(canvas, bitmap, srcX, srcY)` |

### 3.2 Surface Operations

```c
// Skia
auto surface = SkSurface::MakeRenderTarget(grCtx, budgeted, info);
auto surface = SkSurfaces::Raster(info, rowBytes);

// Rosen (GPU)
OH_Drawing_Surface* surface = OH_Drawing_SurfaceCreateFromGpuContext(
    gpuContext, flag, imageInfo);

// Rosen (on-screen)
OH_Drawing_Surface* surface = OH_Drawing_SurfaceCreateOnScreen(
    gpuContext, imageInfo, nativeWindow);

// Common
OH_Drawing_Canvas* canvas = OH_Drawing_SurfaceGetCanvas(surface);
OH_Drawing_SurfaceFlush(surface);          // instead of grCtx->flush()
OH_Drawing_SurfaceDestroy(surface);
```

### 3.3 Bitmap Operations

```c
// Skia
SkBitmap bm;
bm.allocPixels(info);
bm.eraseColor(color);

// Rosen
OH_Drawing_Bitmap* bm = OH_Drawing_BitmapCreate();
OH_Drawing_BitmapFormat fmt = {COLOR_FORMAT_RGBA_8888, ALPHA_FORMAT_OPAQUE};
OH_Drawing_BitmapBuild(bm, width, height, &fmt);
void* pixels = OH_Drawing_BitmapGetPixels(bm);
uint32_t w = OH_Drawing_BitmapGetWidth(bm);
uint32_t h = OH_Drawing_BitmapGetHeight(bm);
OH_Drawing_BitmapDestroy(bm);
```

### 3.4 Path Operations

```c
// Skia
SkPath path;
path.moveTo(x, y);
path.lineTo(x, y);
path.quadTo(x1,y1, x2,y2);
path.cubicTo(x1,y1, x2,y2, x3,y3);
path.arcTo(rect, start, sweep, forceMoveTo);
path.close();
path.addRect(rect);
path.addOval(rect);
path.addCircle(cx,cy,r);
path.addRoundRect(rrect);
path.addPath(other, matrix, addPathMode);
path.setFillType(SkPathFillType::kWinding);

// Rosen (nearly identical API)
OH_Drawing_Path* path = OH_Drawing_PathCreate();
OH_Drawing_PathMoveTo(path, x, y);
OH_Drawing_PathLineTo(path, x, y);
OH_Drawing_PathQuadTo(path, x1, y1, x2, y2);
OH_Drawing_PathCubicTo(path, x1, y1, x2, y2, x3, y3);
OH_Drawing_PathArcTo(path, x1,y1, x2,y2, startDeg, sweepDeg);
OH_Drawing_PathClose(path);
OH_Drawing_PathAddRect(path, left, top, right, bottom);
OH_Drawing_PathAddOval(path, left, top, right, bottom);
OH_Drawing_PathAddCircle(path, cx, cy, r);
OH_Drawing_PathAddRoundRect(path, rrect);
OH_Drawing_PathAddPath(path, other, matrix);
OH_Drawing_PathSetFillType(path, PATH_FILL_TYPE_WINDING);

// Path ops
OH_Drawing_PathOp(path, other, PATH_OP_MODE_INTERSECT);
bool contains = OH_Drawing_PathContains(path, x, y);
OH_Drawing_PathDestroy(path);
```

### 3.5 Matrix Operations

```c
// Skia
SkMatrix m;
m.setScale(sx, sy);
m.setTranslate(dx, dy);
m.setRotate(deg);
m.setConcat(a, b);
m.mapRect(dst, src);

// Rosen
OH_Drawing_Matrix* m = OH_Drawing_MatrixCreate();
OH_Drawing_MatrixSetScale(m, sx, sy, px, py);  // note: needs pivot
OH_Drawing_MatrixSetTranslate(m, dx, dy);
OH_Drawing_MatrixSetRotation(m, deg, px, py);   // note: needs pivot
OH_Drawing_MatrixSetMatrix(m, scaleX, skewX, transX, skewY, scaleY, transY, p0, p1, p2);
OH_Drawing_MatrixConcat(a, b, result);
bool ok = OH_Drawing_MatrixSetRectToRect(m, src, dst, stf);
OH_Drawing_MatrixDestroy(m);
```

### 3.6 Shader Operations

```c
// Skia
auto shader = SkShaders::Color(color);
auto shader = SkGradientShader::MakeLinear(pts, colors, pos, count, tileMode);
auto shader = SkGradientShader::MakeRadial(center, radius, colors, pos, count, tileMode);
auto shader = SkGradientShader::MakeSweep(cx, cy, colors, pos, count);
auto shader = SkImageShader::Make(image, tx, ty, sampling);
auto shader = SkPerlinNoiseShader::MakeFractalNoise(freqX, freqY, octaves, seed);

// Rosen
OH_Drawing_ShaderEffect* OH_Drawing_ShaderEffectCreateColorShaderEffect(color);
OH_Drawing_ShaderEffect* OH_Drawing_ShaderEffectCreateLinearGradient(...);
OH_Drawing_ShaderEffect* OH_Drawing_ShaderEffectCreateRadialGradient(...);
OH_Drawing_ShaderEffect* OH_Drawing_ShaderEffectCreateSweepGradient(...);
OH_Drawing_ShaderEffect* OH_Drawing_ShaderEffectCreateImageShader(...);

// Apply to brush/pen
OH_Drawing_BrushSetShaderEffect(brush, shader);
OH_Drawing_PenSetShaderEffect(pen, shader);
```

### 3.7 Filter Operations

```c
// Skia
auto cf = SkColorFilters::Blend(color, mode);
auto cf = SkColorFilters::Matrix(m);
auto cf = SkColorMatrixFilter::MakeLighting(mul, add);
auto if_ = SkImageFilters::Blur(sigmaX, sigmaY, tileMode, input);
auto if_ = SkImageFilters::DropShadow(dx,dy,sx,sy,color);
auto mf = SkMaskFilter::MakeBlur(style, sigma);

// Rosen
OH_Drawing_ColorFilter* OH_Drawing_ColorFilterCreateBlendMode(color, mode);
OH_Drawing_ColorFilter* OH_Drawing_ColorFilterCreateMatrix(m);
OH_Drawing_ColorFilter* OH_Drawing_ColorFilterCreateLinearToSrgbGamma();
OH_Drawing_ColorFilter* OH_Drawing_ColorFilterCreateSrgbGammaToLinear();
OH_Drawing_ColorFilter* OH_Drawing_ColorFilterCreateCompose(outer, inner);

OH_Drawing_ImageFilter* OH_Drawing_ImageFilterCreateBlur(sigmaX, sigmaY, tileMode);
OH_Drawing_ImageFilter* OH_Drawing_ImageFilterCreateDropShadow(dx,dy,sx,sy,color);
OH_Drawing_ImageFilter* OH_Drawing_ImageFilterCreateCompose(outer, inner);

OH_Drawing_MaskFilter* OH_Drawing_MaskFilterCreateBlur(type, sigma);

// Filter container
OH_Drawing_Filter* filter = OH_Drawing_FilterCreate();
OH_Drawing_FilterSetColorFilter(filter, colorFilter);
OH_Drawing_FilterSetImageFilter(filter, imageFilter);
OH_Drawing_FilterSetMaskFilter(filter, maskFilter);

// Apply filter to brush/pen
OH_Drawing_BrushSetFilter(brush, filter);
OH_Drawing_PenSetFilter(pen, filter);
```

### 3.8 PathEffect Operations

```c
// Skia
auto pe = SkDashPathEffect::Make(intervals, count, phase);
auto pe = SkCornerPathEffect::Make(radius);
auto pe = SkComposePathEffect::Make(outer, inner);

// Rosen
OH_Drawing_PathEffect* OH_Drawing_PathEffectCreateDash(intervals, count, phase);
OH_Drawing_PathEffect* OH_Drawing_PathEffectCreateCorner(radius);
OH_Drawing_PathEffect* OH_Drawing_PathEffectCreateCompose(outer, inner);

// Apply to pen
OH_Drawing_PenSetPathEffect(pen, pathEffect);
```

### 3.9 Text Operations

```c
// Skia
SkFont font(typeface, size);
font.setEdging(SkFont::Edging::kAntiAlias);
SkTextBlob* blob = SkTextBlob::MakeFromString(text, font);

// Rosen
OH_Drawing_Font* font = OH_Drawing_FontCreate();
OH_Drawing_FontSetTypeface(font, typeface);
OH_Drawing_FontSetTextSize(font, size);
OH_Drawing_FontSetHinting(font, hinting);

OH_Drawing_TextBlob* blob = OH_Drawing_TextBlobCreateFromString(text, font, encoding);
// or builder:
OH_Drawing_TextBlobBuilder* builder = OH_Drawing_TextBlobBuilderCreate();
// ... allocate runs, set glyphs/positions ...
OH_Drawing_TextBlob* blob = OH_Drawing_TextBlobBuilderMake(builder);

OH_Drawing_CanvasDrawTextBlob(canvas, blob, x, y);
```

### 3.10 Typeface / FontMgr

```c
// Skia
auto fm = SkFontMgr::RefDefault();
auto tf = fm->makeFromName(name, style);
auto tf = SkTypeface::MakeFromFile(path, index);
auto tf = SkTypeface::MakeFromData(data);

// Rosen
OH_Drawing_FontMgr* fm = OH_Drawing_FontMgrCreate();
OH_Drawing_Typeface* tf = OH_Drawing_FontMgrCreateTypefaceFromName(fm, name, style);
OH_Drawing_Typeface* tf = OH_Drawing_FontMgrCreateTypefaceFromFile(fm, path, index);
```

### 3.11 GPU Context

```c
// Skia
auto grCtx = GrDirectContext::MakeGL();
grCtx->flush();
grCtx->submit();

// Rosen
OH_Drawing_GpuContext* ctx = OH_Drawing_GpuContextCreate(void* /* userData */);
// Flush happens via surface
OH_Drawing_SurfaceFlush(surface);
```

---

## 4. Key Architectural Differences

### 4.1 Paint Model: Unified → Split

**Skia** uses a single `SkPaint` object for both stroke and fill:
```cpp
SkPaint p;
p.setStyle(SkPaint::kFill_Style);   // or kStroke_Style, kStrokeAndFill_Style
p.setColor(0xFF000000);
p.setStrokeWidth(2.0f);
```

**Rosen** splits into `OH_Drawing_Pen` (stroke) and `OH_Drawing_Brush` (fill):
```c
// For fill:
OH_Drawing_Brush* brush = OH_Drawing_BrushCreate();
OH_Drawing_BrushSetColor(brush, 0xFF000000);
OH_Drawing_CanvasAttachBrush(canvas, brush);

// For stroke:
OH_Drawing_Pen* pen = OH_Drawing_PenCreate();
OH_Drawing_PenSetColor(pen, 0xFF000000);
OH_Drawing_PenSetWidth(pen, 2.0f);
OH_Drawing_CanvasAttachPen(canvas, pen);

// For stroke+fill: attach both
OH_Drawing_CanvasAttachPen(canvas, pen);
OH_Drawing_CanvasAttachBrush(canvas, brush);
```

**Implementation impact**: The current `Paint.cc` maps ArkTS `Paint` → `SkPaint`. The Rosen version needs to either:
1. Maintain both a Pen and Brush internally, selecting which to attach based on `Paint.style`
2. Or restructure the ArkTS `Paint` API to expose Pen/Brush separately

Option 1 is recommended for minimal ArkTS-layer changes.

### 4.2 Memory Management: sk_sp → Create/Destroy

**Skia** uses `sk_sp<>` smart pointers with `SkRefCnt`:
```cpp
sk_sp<SkSurface> surface = SkSurface::MakeRenderTarget(...);
// auto-release on scope exit
```

**Rosen** uses explicit C create/destroy pairs:
```c
OH_Drawing_Surface* surface = OH_Drawing_SurfaceCreateFromGpuContext(...);
// ... use ...
OH_Drawing_SurfaceDestroy(surface);
```

**Implementation impact**: The `type-registry.cc` and finalizer system need to be adapted. Instead of calling `->unref()`, finalizers call `OH_Drawing_*Destroy()`. The `graphics_register_refptr` pattern becomes `graphics_register_ptr` (unmanaged) since Rosen doesn't use reference counting.

### 4.3 Drawing Pattern: Immediate Paint → Attached State

**Skia**: Paint is passed as argument to each draw call
```cpp
canvas->drawRect(rect, paint);
canvas->drawPath(path, paint2);
```

**Rosen**: Pen/Brush are attached to canvas, then draw calls use current state
```c
OH_Drawing_CanvasAttachBrush(canvas, brush);
OH_Drawing_CanvasDrawRect(canvas, rect);
OH_Drawing_CanvasDetachBrush(canvas);
```

**Implementation impact**: Each interop draw function needs to attach/detach pen/brush before/after the Rosen draw call. This is a mechanical transformation but affects every draw function.

### 4.4 Filter Container

**Skia**: Filters are set directly on paint
```cpp
paint.setColorFilter(cf);
paint.setImageFilter(if_);
paint.setMaskFilter(mf);
```

**Rosen**: Filters are collected in a `OH_Drawing_Filter` container
```c
OH_Drawing_Filter* filter = OH_Drawing_FilterCreate();
OH_Drawing_FilterSetColorFilter(filter, cf);
OH_Drawing_FilterSetImageFilter(filter, if_);
OH_Drawing_FilterSetMaskFilter(filter, mf);
OH_Drawing_BrushSetFilter(brush, filter);
OH_Drawing_PenSetFilter(pen, filter);
```

---

## 5. Platform Layer: OHOS Engine

### Current OHOS Engine (Skia + EGL)

The existing `ohos/engine.cc` uses:
- **EGL** for OpenGL ES context management (eglGetDisplay, eglCreateContext, eglCreateWindowSurface, eglMakeCurrent, eglSwapBuffers)
- **XComponent** for native window access and touch events
- **GrDirectContext::MakeGL()** for Skia GPU context
- `RedrawerPeerBase` callback structure for platform integration

### Proposed Rosen Engine

Replace EGL+Skia with Rosen native APIs:

```c
// Instead of EGL context + GrDirectContext
OH_Drawing_GpuContext* gpuCtx = OH_Drawing_GpuContextCreate(NULL);

// Instead of SkSurface::MakeRenderTarget
OH_Drawing_Image_Info info = {width, height, COLOR_FORMAT_RGBA_8888, ALPHA_FORMAT_OPAQUE};
OH_Drawing_Surface* surface = OH_Drawing_SurfaceCreateOnScreen(gpuCtx, info, nativeWindow);

// Get canvas for drawing
OH_Drawing_Canvas* canvas = OH_Drawing_SurfaceGetCanvas(surface);

// After drawing
OH_Drawing_SurfaceFlush(surface);

// Cleanup
OH_Drawing_SurfaceDestroy(surface);
OH_Drawing_GpuContextDestroy(gpuCtx);
```

The XComponent integration for touch events and native window access remains unchanged. The `Engine` class would be simplified since EGL management is no longer needed.

### Headers Required

From the OHOS SDK (`usr/include/`):
- `native_drawing/drawing_*.h` — All 2D graphics
- `native_window/external_window.h` — OHNativeWindow for surface creation
- `native_buffer/buffer_handle.h` — Buffer handle for pixel data
- `ace/xcomponent/native_interface_xcomponent.h` — XComponent (already used)
- `hilog/log.h` — Logging (already used via `oh_sk_log.h`)

---

## 6. Missing Features / Gaps

The following Skia features used in `arktsx/graphics/src/cpp/` have **no direct Rosen NDK equivalent**:

| Feature | Skia API | Compatibility Policy |
|---------|----------|---------------------|
| `SkCodec` (image decoding) | `SkCodec::MakeFromData()` | Use `@ohos.multimedia.image` framework API, then wrap as `OH_Drawing_Image` or `OH_Drawing_PixelMap` |
| `SkPictureRecorder` (full) | `SkPictureRecorder::beginRecording()` | Use `OH_Drawing_RecordCmdUtils` / `OH_Drawing_RecordCmd` |
| `SkRuntimeEffect` (custom shaders) | `SkRuntimeEffect::MakeForShader()` | **Compile-time skip** (see policy below) |
| `SkRuntimeShaderBuilder` | `SkRuntimeShaderBuilder` | **Compile-time skip** (see policy below) |
| `SkPaint::getFillPath()` | `paint.getFillPath()` | `OH_Drawing_PenGetFillPath()` (available in pen) |
| `SkPixmap` (direct pixel access) | `SkPixmap` | Use `OH_Drawing_Bitmap` pixel access or `OH_Drawing_PixelMap` |
| `SkColorSpace` | `SkColorSpace` | `OH_Drawing_ColorSpace` or `OH_NativeColorSpaceManager` |
| `SkFontMgr::makeFromData()` | `fm->makeFromData(data)` | `OH_Drawing_FontMgrCreateTypefaceFromData()` (if available) |
| `SkDashPathEffect::Make()` | `SkDashPathEffect::Make()` | `OH_Drawing_PathEffectCreateDash()` |
| `SkPathMeasure` | `SkPathMeasure` | **Reimplement in C++** (see policy below) |
| `SkPathSegmentIterator` | Custom path iteration | Bundled with PathMeasure reimplementation |
| `SkBlender` (custom blend) | `SkBlender::Mode()` | `OH_Drawing_BrushSetBlendMode()` covers standard modes only |
| `SkPixelRef` | `SkPixelRef` | No direct equivalent |
| `SkDrawable` | `SkDrawable` | No direct equivalent |
| `SkFrameInfo` / animation | Frame timing data | Use `native_vsync` APIs instead |

### Compatibility Policy: RuntimeEffect / Custom Shaders

**Policy: Compile-time skip with capability flag**

Rosen's NDK does not expose custom shader creation (no equivalent to `SkRuntimeEffect::MakeForShader()` or `SkRuntimeShaderBuilder`). Rather than depending on private Rosen C++ headers, we stub these out at compile time.

**Implementation:**
1. Add `#ifdef USE_ROSEN` guards in `RuntimeEffect.cc` and `RuntimeShaderBuilder.cc` that return `nullptr` for all creation functions
2. Add a native `capabilities` query function:
```c
// In graphics-interop or platform-api
bool impl_hasRuntimeShaders() { return false; }  // Rosen backend
KOALA_INTEROP_0(hasRuntimeShaders, KBool)
```
3. On the ArkTS side, the framework checks `hasRuntimeShaders()` before attempting to create runtime effects
4. Apps that require custom shaders get a graceful degradation path (fallback to gradient/image shaders)
5. If a future Rosen SDK version exposes `Drawing::RuntimeShader`, we can flip the flag and wire up the implementation without ArkTS-layer changes

**Files affected:** `RuntimeEffect.cc`, `RuntimeShaderBuilder.cc`, new `capabilities.cc`

### Compatibility Policy: PathMeasure

**Policy: Reimplement in C++ using Rosen path data**

Rosen's NDK has no `PathMeasure` equivalent. Instead of deferring or skipping, we port the path measurement algorithm to work directly with `OH_Drawing_Path`.

**Implementation:**
1. Create `PathMeasure.cc` (Rosen variant) that extracts path verb/point data from `OH_Drawing_Path` using Rosen's path iteration APIs (or by flattening to line segments)
2. Core algorithm: decompose path into segments (move, line, quad, cubic, close), compute cumulative arc lengths, support `getLength()`, `getSegment()`, `getMatrix()`, `isClosed()`, `nextContour()`
3. The implementation is self-contained — no Skia dependency, no private Rosen headers
4. The `SkPathSegmentIterator` functionality is bundled into the same module since measurement requires segment iteration

**Key functions to implement:**
```c
// Internal C++ class (not exposed via Rosen NDK, pure computation)
class RosenPathMeasure {
public:
    RosenPathMeasure(OH_Drawing_Path* path, bool forceClosed);
    float getLength();
    bool getSegment(float startD, float stopD, OH_Drawing_Path* dst, bool startWithMoveTo);
    bool getMatrix(float distance, OH_Drawing_Matrix* matrix, int flags);
    bool isClosed();
    bool nextContour();
};
```

**Approach:** Flatten each contour to a polyline (adaptive subdivision for quad/cubic curves), then compute arc-length parameterization. This is a well-known algorithm and can be ported from Skia's implementation with appropriate licensing consideration.

**Files affected:** `PathMeasure.cc`, `PathSegmentIterator.h` (adapted for Rosen)

### Assessment

Most core rendering features (canvas, shapes, paths, transforms, text, images, shaders, filters, masks) have direct Rosen equivalents. The two features requiring explicit compatibility work are:
1. **RuntimeEffect/Custom shaders** — Compile-time skip with `hasRuntimeShaders()` capability flag for graceful degradation
2. **PathMeasure** — Full C++ reimplementation using path decomposition and arc-length parameterization

---

## 7. Implementation Plan

### Phase 1: Core Interop Layer

Create `graphics-interop-rosen.cc` parallel to `graphics-interop.cc`:
1. Replace all `SkCanvas` calls with `OH_Drawing_Canvas*` calls
2. Replace `SkPaint` with internal `Pen + Brush` pair, mapping style to attach/detach
3. Replace `sk_sp<>` lifecycle with `OH_Drawing_*Create/Destroy` pairs
4. Adapt `type-registry.cc` to register Rosen types

### Phase 2: Platform Engine

Create `ohros/engine.cc` parallel to `ohos/engine.cc`:
1. Replace EGL init with `OH_Drawing_GpuContext` + `OH_Drawing_SurfaceCreateOnScreen`
2. Keep XComponent for window access and input events
3. Replace `GrDirectContext::MakeGL()` with `OH_Drawing_GpuContextCreate()`
4. Replace `surface->getCanvas()` with `OH_Drawing_SurfaceGetCanvas()`
5. Replace `grCtx->flush()` with `OH_Drawing_SurfaceFlush()`

### Phase 3: Type-Specific Files

For each `X.cc` file in `graphics/src/cpp/`, create a Rosen variant:

| File | Rosen Approach |
|------|---------------|
| `Canvas.cc` | Direct mapping, attach pen/brush per draw call |
| `Paint.cc` | Internal pen+brush pair, style determines which to attach |
| `Path.cc` | Direct mapping, near-identical API |
| `Matrix.cc` | Direct mapping |
| `Bitmap.cc` | Direct mapping |
| `Surface.cc` | Use `OH_Drawing_Surface*` instead of `sk_sp<SkSurface>` |
| `DirectContext.cc` | Use `OH_Drawing_GpuContext*` instead of `GrDirectContext` |
| `Image.cc` | Use `OH_Drawing_Image*` instead of `sk_sp<SkImage>` |
| `Shader.cc` | Use `OH_Drawing_ShaderEffect*` |
| `ColorFilter.cc` | Use `OH_Drawing_ColorFilter*` + `OH_Drawing_Filter` |
| `ImageFilter.cc` | Use `OH_Drawing_ImageFilter*` + `OH_Drawing_Filter` |
| `MaskFilter.cc` | Use `OH_Drawing_MaskFilter*` + `OH_Drawing_Filter` |
| `PathEffect.cc` | Use `OH_Drawing_PathEffect*` |
| `Font.cc` | Use `OH_Drawing_Font*` |
| `Typeface.cc` | Use `OH_Drawing_Typeface*` |
| `TextBlob.cc` | Use `OH_Drawing_TextBlob*` |
| `FontMgr.cc` | Use `OH_Drawing_FontMgr*` |
| `Region.cc` | Use `OH_Drawing_Region*` |
| `PictureRecorder.cc` | Use `OH_Drawing_RecordCmdUtils*` |
| `Picture.cc` | Use `OH_Drawing_RecordCmd*` |
| `RuntimeEffect.cc` | Compile-time skip — return nullptr, expose `hasRuntimeShaders() = false` |
| `PathMeasure.cc` | Reimplement — self-contained C++ path measurement using Rosen path data |
| `Codec.cc` | Use framework `@ohos.multimedia.image` API |

### Phase 4: Build Integration

Backend variants are selected at package time, not with a Meson option: one
configure builds both `skia/` and `rosen/`, and the package's build hook
(`hook/build.yml`) picks between them with mutually exclusive tags:

```
arkui3 build -p ohos --tag rosen
```

The variants themselves still use compile-time `#ifdef` / separate source
directories (`src/cpp/skia/` vs `src/cpp/rosen/`).

---

## 8. Object Lifecycle Comparison

### Skia (current)

```
Create: sk_sp<SkX> obj = SkX::Make(...)   (refcount = 1)
Register: graphics_register_refptr(obj.get())   (refcount = 2)
Use: obj->method()
Finalize: obj->unref()   (refcount = 1, then 0 → delete)
```

### Rosen (proposed)

```
Create: OH_Drawing_X* obj = OH_Drawing_XCreate()
Register: graphics_register_ptr(obj)   (no refcount, unmanaged)
Use: OH_Drawing_XMethod(obj, ...)
Finalize: OH_Drawing_XDestroy(obj)   (manual free)
```

The `type-registry.cc` needs new type entries for all `OH_Drawing_*` opaque types. Finalizer functions change from `->unref()` to `OH_Drawing_*Destroy()`.

---

## 9. Enum Mapping

### BlendMode

Skia and Rosen use the same enum values (CLEAR through LUMINOSITY). Direct cast is safe.

### ColorFormat

| Skia | Rosen |
|------|-------|
| `kUnknown_SkColorType` | `COLOR_FORMAT_UNKNOWN` |
| `kAlpha_8_SkColorType` | `COLOR_FORMAT_ALPHA_8` |
| `kRGB_565_SkColorType` | `COLOR_FORMAT_RGB_565` |
| `kARGB_4444_SkColorType` | `COLOR_FORMAT_ARGB_4444` |
| `kRGBA_8888_SkColorType` | `COLOR_FORMAT_RGBA_8888` |
| `kBGRA_8888_SkColorType` | `COLOR_FORMAT_BGRA_8888` |

### FillType (Path)

| Skia | Rosen |
|------|-------|
| `SkPathFillType::kWinding` | `PATH_FILL_TYPE_WINDING` |
| `SkPathFillType::kEvenOdd` | `PATH_FILL_TYPE_EVEN_ODD` |
| `SkPathFillType::kInverseWinding` | `PATH_FILL_TYPE_INVERSE_WINDING` |
| `SkPathFillType::kInverseEvenOdd` | `PATH_FILL_TYPE_INVERSE_EVEN_ODD` |

### ClipOp

| Skia | Rosen |
|------|-------|
| `SkClipOp::kDifference` | `DIFFERENCE` |
| `SkClipOp::kIntersect` | `INTERSECT` |

### LineCap / LineJoin

| Skia | Rosen |
|------|-------|
| `SkPaint::kButt_Cap` | `LINE_FLAT_CAP` |
| `SkPaint::kRound_Cap` | `LINE_ROUND_CAP` |
| `SkPaint::kSquare_Cap` | `LINE_SQUARE_CAP` |
| `SkPaint::kMiter_Join` | `LINE_MITER_JOIN` |
| `SkPaint::kRound_Join` | `LINE_ROUND_JOIN` |
| `SkPaint::kBevel_Join` | `LINE_BEVEL_JOIN` |
