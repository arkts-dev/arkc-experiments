# L2 aesthetic scorer — model vendoring recipe

`arktsx.aesthetics`' `LocalAestheticScorer` loads a `.param`/`.bin` pair through the
ncnn `InferenceSession` (`arktsx.cv`) and interprets the output as a single logit
(sigmoid) or an N-bin distribution (softmax expectation over 0..1). The scorer and
the full cascade are complete; **only the weights are missing**. This file is the
exact recipe to produce them.

## Model choice

Two off-the-shelf no-reference aesthetic scorers fit the ncnn runtime:

| Model | Head | Size | Notes |
|-------|------|------|-------|
| **NIMA** (MobileNet backbone) | 10-way softmax over MOS 1..10 | ~15 MB | `interpretOutput` already reads the 10-bin expectation directly |
| **LAION aesthetic predictor** | linear head on CLIP ViT-B/32 | ~340 MB (CLIP) | needs the CLIP backbone; too heavy for on-device default |

NIMA (MobileNet) is the default. Reference weights: `idealo/image-quality-assessment`
(MobileNet NIMA). Convert with `pnnx` (already checked out at
`third-party/ncnn/tools/pnnx`).

## Conversion

```bash
cd third-party/ncnn
# 1. export the PyTorch model to a traced module (model.py defines the
#    MobileNet backbone + the 10-way softmax head, loads the .pth weights,
#    and evaluates a [1,3,224,224] tensor).
python model.py --weights nima_mobilenet.pth --export nima_mobilenet.pt

# 2. pnnx: PyTorch -> ncnn .param/.bin
./build/ncnn-src/tools/pnnx/build-pnnx/pnnx nima_mobilenet.pt inputshape=[1,3,224,224]
#    -> nima_mobilenet.param, nima_mobilenet.bin
```

Copy the two outputs into `arktsx/cv/models/` as `aesthetic_nima.param` /
`aesthetic_nima.bin`.

## Conversion that actually works (2026-09-11)

The pnnx-from-source route above needs a CUDA-free libtorch. The path that
produced the current working `aesthetic_nima.{param,bin}` avoids it:

```bash
pip3 install onnxsim onnx2torch pnnx   # pip pnnx is fine for CONVERSION;
                                       # only the runtime must be the vendored ncnn
python3 - <<'PY'
import torch, torch.nn as nn
from onnx2torch import convert
from onnxsim import simplify
import onnx
sm, ok = simplify(onnx.load("nima_aesthetic.onnx"))   # bakes Cast/ReadVariableOp weight blobs
onnx.save(sm, "nima_sim.onnx")
model = convert("nima_sim.onnx"); model.eval()
class FlattenSwallowAxes(nn.Module):
    # pnnx leaves Squeeze as an unconvertible torch.* layer; flatten(1) is
    # shape-identical for (B,C,1,1)->(B,C) and the FX forward passes axes.
    def forward(self, x, axes=None): return x.flatten(1)
def patch(parent):
    for name, child in parent.named_children():
        if "Squeeze" in type(child).__name__: setattr(parent, name, FlattenSwallowAxes())
        else: patch(child)
patch(model)
traced = torch.jit.trace(model, torch.zeros(1, 3, 224, 224))
traced.save("nima.pt")
PY
pnnx nima.pt inputshape=[1,3,224,224] fp16=0    # fp16=0: vendored ncnn rejects the
                                                # fp16 storage flags pip-pnnx emits
```

Verified faithful: same-image expectations match onnxruntime to ~1e-3 (the
residual is ncnn summation-order drift), and distinct inputs score distinctly.

**Pitfalls found the hard way:**
- The checkout's `tools/onnx/onnx2ncnn` (build standalone: `protoc onnx.proto
  --cpp_out=. && g++ -O2 onnx2ncnn.cpp onnx.pb.cc -lprotobuf`) produces a
  **dead graph** for this model — constant output for every input, bit-identical
  across noise vs screenshots. Do not use it for MobileNet-family graphs.
- pnnx default `fp16=1` writes weight storage the vendored runtime refuses
  ("weights unavailable" from `LocalAestheticScorer`).
- The ONNX→ncnn path must go through torch (onnx2torch) because pip pnnx has no
  ONNX input.
- When checking conversion fidelity against onnxruntime, replicate the native
  preprocessing exactly: `CvOps_ResizeRgba` is **nearest-neighbor integer
  subsampling**, then `v/127.5 - 1.0` planar RGB — a bilinear reference will
  disagree by more than the conversion error and send you chasing ghosts.

## Integration (channel count + preprocessing)

The scorer's input path is already implemented for this model: `score()` resizes
to RGBA, then `prepareInput` converts RGBA uint8 → **planar RGB float32 in
[-1,1]** (MobileNet `preprocess_input`) and feeds `session.setInput(addr, w, h, 3)`.
`interpretOutput` reads the 10 logits and applies the softmax expectation. So the
only missing piece is the weights themselves — no scorer change is needed when the
`.param`/`.bin` land. (If you convert a model with a 4-channel input instead, add
a matching 4-channel path to `prepareInput`.)

## Upload

Once the weights are in `models/`, add `aesthetic_nima.param` / `aesthetic_nima.bin`
to `MODEL_FILES` in `upload-models.mjs`, bump the version in both `upload-models.mjs`
and `get-models.mjs`, then:

```bash
cd arktsx/cv
npm run vendor:models            # fetch the existing archive (sanity)
npm run upload:models -- --upload   # publishes cv-models-<ver>.zip to Nexus (OPENLAB creds)
```

L2 is on by default: `AestheticsCascade` falls back to the vendored
`../cv/models/aesthetic_nima.{param,bin}` when no explicit path is set, so the neural
prior works out of the box on a workspace checkout. The `AESTHETICS_L2_PARAM` /
`AESTHETICS_L2_BIN` env override (or a `CascadeConfig` path) still wins when you want a
different model; `AESTHETICS_L2_WIDTH` / `AESTHETICS_L2_HEIGHT` override the 224 default.

Weights are **never committed to git** — they live only in the Nexus archive, fetched
by `npm run vendor:models` (same as scrfd/gaze/iris today).
