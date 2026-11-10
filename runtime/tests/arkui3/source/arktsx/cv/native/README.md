# Native layer

The `CvNativeModule` native library is wired into `compile` (`idl2peer && compile:native && compile:ets`).

## Layout

- `idl/cv/CvOps.idl` — native SIMD ops (grayscale / resize / crop).
- `idl/cv/InferenceSession.idl` — model load/run contract (the swappable runtime boundary).
- `src/cpp/CvOps.cc` — SIMD implementations.
- `src/cpp/InferenceSession.cc` — ncnn implementation (gated by `KOALA_CV_NCNN`).
- `meson.build` — links `subprojects/ncnn/build/src/libncnn.a`.
- `meson_options.txt` — `inference_backend` combo (`ncnn` default, `none` = stub, `onnx` = future).

## Swappable runtime

The on-device neural runtime is **ncnn by default**, selected via meson:

```
meson setup build/native -Dinference_backend=ncnn   # default
meson setup build/native -Dinference_backend=none   # stub, no runtime deps
```

`InferenceSession.idl` is the load/run contract; the concrete runtime is an
implementation detail behind it. Swapping to ONNX later means adding an
`onnx` backend behind the same IDL, not changing the ArkTS API.

GPU inference: the native layer calls `enableGpuIfAvailable(net)` (gpu-util.h)
before loading each model. When the linked ncnn prebuilt is built with
`NCNN_VULKAN=ON`, this enables Vulkan compute if a GPU is present and silently
falls back to CPU otherwise (the loader is dlopen'd at runtime). Rebuild the
prebuilt with `NCNN_VULKAN=ON ./build.sh` in `third-party/ncnn` to opt in.

## Fetch + build ncnn (once per checkout)

```bash
cd arktsx/cv
npm run vendor:ncnn
```

`subprojects/ncnn/` is gitignored (fetched, not committed).

## ncnn gotchas

- `load_model(const unsigned char*)` **references** (does not copy) the weight
  memory and returns bytes-consumed, not an error code — retain the buffer and
  treat any non-throw as success.
- `load_param_mem(const char*)` returns `int` (0 on success).
- `Mat::total()` includes SIMD channel-stride padding — copy per channel with
  `Mat::channel(q)`, don't `memcpy(total() * elemsize)`.
- Always use an owning `Mat(w,h,c)` + `memcpy` for inputs; a `Mat(w,h,c, ptr, 4u)`
  that borrows external memory has a null `refcount` and crashes in the inplace
  `lightmode` path.
- The `Input` layer needs explicit dims: `Input in0 0 1 in0 0=w 1=h 2=c`.
- `extractor.input(name, mat)` / `extract(name, out)` use blob **names**
  (`net.input_names()[0]` / `net.output_names()[0]`), not fixed indices.
