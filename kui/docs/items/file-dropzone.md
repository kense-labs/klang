# FileDropzone

Select or drop local files and track each upload attempt.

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
kui add file-dropzone
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.file_dropzone;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_file_dropzone::new("file-dropzone");
    kui_file_dropzone::render(state, ui)
}
```

## Interaction

Consume the bytes from Upload and report progress, failure or success against its ticket. Retry gets a fresh ticket.

## API

`report` · `(ticket: u64, state: UploadState, cx)`

Consume the bytes from Upload and report progress, failure or success against its ticket. Retry gets a fresh ticket.

Event: `FileEvent`.

## Motion

Retains outgoing row until the spring ends and retargets file hover on the native and browser paths.

Desktop GPU and web use the exact same pure K KUI component.
