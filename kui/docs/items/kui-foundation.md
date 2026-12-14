# KUI foundation

Theme tokens, motion presets, and `init` for every KUI app.

## Install

```bash
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Library examples use `kui::` imports. Call `kui::init(cx)` before opening windows.
See the [platform guide](https://github.com/kense-labs/KUI/blob/main/docs/PLATFORMS.md)
for features and host setup. Use `kui.engine.gpu` for native Metal/Vulkan/D3D12 or `kui.engine.wasm_bridge` for WebAssembly.

To own this component's source instead:

```bash
kui init
# or
kui add kui-foundation
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
kui::foundation::init(cx);
let theme = kui::foundation::Theme::global(cx);
```

## Notes for AI

Install once per app. Components do not reinstall foundation by default.
