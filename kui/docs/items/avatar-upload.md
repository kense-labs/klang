# AvatarUpload

Choose a profile image and edit its crop before applying it.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Library examples use `kui::` imports. Call `kui::init_theme()` before rendering the first frame.
See the [platform guide](https://github.com/kense-labs/KUI/blob/main/docs/PLATFORMS.md)
for features and host setup. Use `kui.engine.gpu` for native Metal/Vulkan/D3D12 or `kui.engine.wasm_bridge` for WebAssembly.

To own this component's source instead:

```bash
kui init
kui add avatar-upload
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.avatar_upload;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_avatar_upload::new("avatar-upload");
    kui_avatar_upload::render(state, ui)
}
```

## Interaction

Choose or drop a valid photo, zoom and pan the crop, then handle Upload with bytes and normalized crop coordinates.

## API

`finish` · `(ticket: u64, result: Result<(), String>, cx)`

Choose or drop a valid photo, zoom and pan the crop, then handle Upload with bytes and normalized crop coordinates.

Event: `AvatarEvent`.

## Motion

Crop diameter springs in both directions, upload ring consumes real progress, and successful completion emits the expanding ring.

Desktop GPU and web use the exact same pure K KUI component.
