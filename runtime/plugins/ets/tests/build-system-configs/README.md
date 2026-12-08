# Build-system CTS compiler configurations

Each case has one `configs.json` manifest here, shared by `ets-cts-7.0` and
`ets-templates`, and by the declaration and binary metadata variants. The keys
are the runtime JSON filenames named by `arktsconfig` in the test metadata
(or paths such as `pre/arktsconfig-pre.json`, relative to the case directory).
URunner writes the real JSON next to the generated tests before reading their
metadata. Keep compilation flags and test-file dependencies in the ETS metadata.

Each config can specify `package`, `baseUrl`, `rootDir`, `outDir`, `files` and
`dependencies`. Path options and `files` are relative to the generated case
directory. `baseUrl` defaults to that directory, and `cacheDir` is its `decls`
subdirectory. An absent `files` key preserves glob-based source discovery. An
absent `package` or `rootDir` stays absent. Case-specific dependency paths use
`${CASE}` for the generated source directory and `${INTERMEDIATE}` for the
corresponding compiler-output directory.

URunner adds the standard-library ABC mappings from `../../stdlib-packages.txt`,
the inventory shared by the CMake and GN compiler config writers. The metadata
fixtures preserve their historical `escompat` mapping and omit `std/dfx`.
