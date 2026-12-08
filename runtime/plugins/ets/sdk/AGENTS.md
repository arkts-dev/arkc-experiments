# Bundled ArkTS SDK

The SDK retains two explicit modules in `arkts/`: `@arkts.collections` and
`@arkts.math.Decimal`. They depend on the standard library, not platform-device
APIs. Their errors use `Error` with the existing BusinessError name, numeric code
and message. External platform SDKs supply device `@ohos.*` modules.

The CMake `etssdk` target compiles and links both modules into `etssdk.abc` and
runs the verifier. The GN common SDK package likewise contains the two modules.
Keep the frontend module mappings and SDK source packaging in sync.
Run the retained SDK tests with `./test.sh sdk` from the repository root
after building `etssdk`.
