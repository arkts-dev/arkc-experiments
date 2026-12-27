# Public API Agent Guide

Use this file for work under `public/` together with the repository-level `AGENTS.md`.

The public plugin interface consists of the handwritten headers in
`include/arkts/`. See [the plugin contract](README.md) for entry points
and lifetimes. The compiler implements the API in `plugin.cpp`. Its
compilation context in `public.h` is internal.

Validate changes with the native frontend tests, the external plugin
integration target `es2panda-api-abi-test` and a clean ArkUI3 SDK build.

## Plugin API Guardrails

- Keep Plugin API growth minimal; prefer existing API if it already expresses required behavior.
- Keep the headers independent of compiler implementation headers. Exercise the public operation through a real consumer.
