# Demo models

| File | Source | License | Shipping |
|------|--------|---------|----------|
| Fox.glb | [glTF Sample Assets: Fox](https://github.com/KhronosGroup/glTF-Sample-Assets/tree/main/Models/Fox) | CC0 1.0 (model) / CC BY 4.0 (rig & animation) | fetched from Nexus (160 KB) |
| AnimatedMorphCube.glb | [glTF Sample Assets: Animated Morph Cube](https://github.com/KhronosGroup/glTF-Sample-Assets/tree/main/Models/AnimatedMorphCube) | CC0 1.0 (Microsoft) | committed (7 KB) |
| FlightHelmet.glb | [glTF Sample Assets: Flight Helmet](https://github.com/KhronosGroup/glTF-Sample-Assets/tree/main/Models/FlightHelmet) | CC0 1.0 (Gary Hsu) | fetched from Nexus (8.5 MB) |

Large binaries are not committed. `get_models.mjs` downloads them from the
artifact repo (`scene-models/v1`) and runs automatically before `compile:ets`
/ `compile:demo`; `upload.mjs --upload` republishes the archive after a model
changes. When regenerating FlightHelmet.glb, resize from the pristine source
in ONE gltf-transform pass — a second resize pass over already-resized
textures corrupts mesh accessor data (see THIRD-PARTY notes in the archive).

Camera framing notes: Fox is authored in centimeters (~90 units, scaled
0.02x), FlightHelmet at real-world scale (~0.35 units tall).
