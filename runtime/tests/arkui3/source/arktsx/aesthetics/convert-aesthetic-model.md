# SPbU aesthetic models — conversion, parity and vendoring

The cascade's guideline L2 (`GuidelineEnsemble`) and the affordance detector
(`Yolov8UiDetector`) run the SPbU `llm-for-gui` models converted to ncnn
(vendored runtime commit `c189d88-r2`, the same build `arktsx.cv` links).
This is the recipe that produced `aesthetics-models-1.0.0.zip` — and the
contract any future re-conversion must keep.

## Models

| model | source (SPbU Stage-6) | ncnn graph | input contract |
|---|---|---|---|
| resnet50 ×5 vendors (Apple/Google/Huawei/Microsoft/Samsung) | `metrics/aesthetics/guidelines_agents_ResNet50/impl/<Vendor>.keras` | BN folded into conv bias; ends in Sigmoid | 224×224 RGB, nearest **center-aligned** (integer `(2d+1)*s/(2n)`), /255, planar f32 CHW |
| yolov8-ui21 | `metrics/touch_target_size/yasirfaizahmed_yolov8/impl/best.pt` | DFL+decode inlined; emits (25, 8400): rows 0–3 xywh in 640-space, rows 4–24 class sigmoids | 640×640 square letterbox (pad 114, center), bilinear (float64, round half-up), /255, planar f32 CHW |

Runtime configuration (both scorers): CPU, `setFp16(0)`, single thread —
the fp32 path is the parity contract (ncnn's default fp16 drifts scores and
packed multi-thread reductions are not run-to-run reproducible).

## Conversion pipeline (host)

Run in the `aestetic` workspace (`parity/` — see MODELS_PLAN.md there for
the full log):

1. **Dump keras weights by layer name** (venv pinned to the SPbU archive):
   `venv-ref/bin/python tools/dump_keras_weights.py <Vendor>[,...]`
2. **Port + BN-fold** into a bias-ful torch ResNet50, jit-trace:
   `venv-conv/bin/python tools/fold_resnet50.py --vendor <Vendor>`
   (fold: `W' = W·γ/√(var+ε)`, `b' = (b−mean)·γ/√(var+ε)+β`; keras convs have
   `use_bias=True` and the c189d88 pnnx Conv+BN fusion assumes bias-free
   convs — folding removes BN from the graph entirely)
3. **ncnn via the version-matched pnnx** (built from the same `c189d88`
   tree — pip pnnx/ncnn are NOT version-compatible):
   `ncnn-src/tools/pnnx/build/src/pnnx folded.ts inputshape=[1,3,224,224] fp16=0 ncnnparam=model.param ncnnbin=model.bin`
4. **YOLOv8**: `ultralytics export format=torchscript imgsz=640` → same pnnx.
5. **Parity gates** (`tools/run_parity.py`, corpus = archive `full_output/`
   + local golden + synthetic edges; references from the ORIGINAL models in
   the archive-pinned venv):
   - ResNet50 fp32: max |Δ| ≤ 1e-3, 0 tag flips @0.5, Spearman ≥ 0.999
     (achieved: 2.2e-5 / 0 / 1.000000 over 2635 images)
   - YOLOv8: raw tensor Δ ≤ 1e-4 (cls), decoded box-match ≥ 95% IoU 0.9
     (achieved: 100% / 48973 boxes)
   - In-framework (demo `l2-parity.ets` vs the same references): ResNet
     max |Δ| ≤ 2e-3 (achieved 1.5e-5), YOLO box-match ≥ 95% (achieved 99.9%)
   - E2E vs the live SPbU service: the binarized guideline metric
     (mean of vendor tags) must match exactly (achieved Δ = 0.0)

The preprocessing contracts above are implemented **twice, identically**:
`lib/guideline-scorer.ets` / `lib/ui-detector.ets` (ArkTS, runtime) and the
reference generator (`parity/tools/gen_reference.py`). Change one → change
both → re-run parity. (PIL/cv2 resize is NOT the reference: their float
tie behavior is not reproducible in integer math.)

## Vendoring (Nexus)

Weights never live in git. `models/` carries only per-model
`manifest.json` (input/output contract + sha256).

```bash
cd arktsx/aesthetics
npm run vendor:models        # fetch aesthetics-models-<ver>.zip from Nexus,
                             # verify SHA256SUMS, build models/l2-ensemble/
npm run upload:models -- --upload   # publish a new version (OPENLAB creds)
```

Layout: `models/resnet50-<vendor>/<ver>/{model.param,model.bin,manifest.json}`,
`models/yolov8-ui21/<ver>/…`, plus the flat `models/l2-ensemble/{Vendor}.{param,bin}`
that `AESTHETICS_L2_DIR` points at. Wiring (see also the package README):

```
AESTHETICS_L2_DIR=models/l2-ensemble
AESTHETICS_YOLO_PARAM=models/yolov8-ui21/1.0.0/model.param
AESTHETICS_YOLO_BIN=models/yolov8-ui21/1.0.0/model.bin
```

L2 resolution order in the cascade: `AESTHETICS_L2_DIR` (this ensemble) →
`AESTHETICS_L2_{PARAM,BIN}` (single model) → the NIMA default vendored with
cv (`arktsx/cv/models`, see `../cv/convert-aesthetic-model.md`).

## Deep assessment (the unified loop)

The a2ui-server test page's **Analyze with models** button runs the full
cascade in one judgement over the CURRENT scene:

```
renderer aesthetics.report ──(WS)──► page stashes boxes [{id,type,x,y,w,h,path,p,text?}]
page captures STF preview ──POST /v1/score/image (image + boxes + profile)──► proxy
proxy ──boxes.json+request──► cascade subprocess (eval.ets): L0 with REAL component
ids + L1 pixels + L2 SPbU ensemble + L2b YOLO in ONE judgement
◄── judgement: 12 axes, neuralPrior, detections[], violations[] with fixes
```

- **violations** carry `source` badges: `l0` tree geometry, `l1` pixel
  heuristics, `l2` SPbU ensemble (per-vendor below-threshold advisories +
  ensemble-low warn), `l2b` YOLO touch targets, `analyzer`, `l3`.
- **fixes** (`{targetId, field, value}`) are mechanical a2ui edits:
  `itemMargin` (spacing grids, stamped Row/Column parents), `padding`
  (undersized touch targets), `fontColor` (contrast). Applying = a real
  `updateComponents` message; the scene re-renders.
- **detections** is the full YOLO object inventory (the SPbU service's
  blocks view, plus the matched component id the service never had):
  `{cls, conf, bbox, interactive, coverage%, touchCompliant, padNeeded,
  matchedComponentId}` — the page draws them as an overlay on the preview.

### Proxy API

`POST /v1/score/image` (multipart): `image` (required), `boxes` (the
report boxes JSON array), `profile` (us|eu|cn|jp), `intent`, `screenId` →
`{"job_id"}`; poll `GET /v1/jobs/{id}` until `done`. JSON body variant:
`POST /v1/score` with `imageB64`/`dump`/`boxes`/`a2ui`.

## SFX (portable single-file service)

`aesthetics/scripts/pack-sfx.sh [--arch x86|arm]` packages the evaluator
service + cascade + vendored models + node + arkts CLI as one executable
(`aesthetic-server-sfx`, launcher + tar.zst payload):

```bash
cd arktsx/aesthetics && npm run vendor:models   # weights from Nexus
aesthetics/scripts/pack-sfx.sh --arch x86       # or arm (cross-builds ncnn+server)
./aesthetic-server-sfx                           # extracts, binds 0.0.0.0:3099
EST_BIND=0.0.0.0:4099 ./aesthetic-server-sfx     # second instance
```

Env (see `server/run.sh` inside the payload): `EST_BIND`, `EST_ANALYZER_URL`
(unset ⇒ analyzer backend skipped), `AESTHETICS_L2_DIR`, `AESTHETICS_YOLO_*`.
Published to Nexus as `aesthetic-server-sfx/<ver>/…-linux-{x64,arm64}` +
`catalog.json` (`npm run upload:sfx -- --upload` in `aesthetics/`).
