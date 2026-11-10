# platforms/ohos — native module delivery

The `.so` files are **not** built by hvigor. They are cross-compiled by
`arktsx/scripts/build-native.mjs` through the package's own npm scripts and
installed into `prebuilts/ohos-arm64/`:

    npm run compile:native:ohos-arm64     # build-native.mjs → prebuilts/ohos-arm64/

The package declares what it ships in `hook/build.yml`:

    code_assets:
      ohos:
        arm64:
          - id: mymodule
            path: prebuilts/ohos-arm64/libMyNativeModule.so

`arkui3 build -p ohos` collects the declarations into the app module's
`entry/libs/arm64-v8a/` — the directory hvigor packages into the HAP — so the
app needs no hardcoded dependency entry. The ArkTS side of the package is
compiled to `.abc` by the arkts toolchain, not by this module.
