# Cordis source transforms

## Optional build driver

`k-cordis-source` loads a project-selected source transform before compilation. The provider receives source files through the C ABI contract in `extensions/cordis/src/source_transform.h` and emits ordinary K modules, build assets, and source maps. The driver verifies the manifest, lock and tracked inputs, then passes the generated entry module to `k check` or `k build`. It publishes a build bundle after a successful build.

Standalone Cordis builds enable the driver by default. Integrated builds can enable `K_BUILD_CORDIS_SOURCE=ON`. Run `k-cordis-source --help` for its options. The repository's `cordis_source_transform` test covers multi-module output, diagnostic mapping, input drift, lock verification and concurrent publication. [Tests](../testing.md#running-the-suite)
