# PacketDissector

Inspect captured frames with protocol layer trees, redaction markers, and hex/ASCII dumps.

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
kui add packet-dissector
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.packet_dissector;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_packet_dissector::new("packet-dissector");
    kui_packet_dissector::render(state, ui)
}
```

## Interaction

Filter frames by protocol or error state, then select any row to inspect decoded protocol layers, redacted field warnings, and the 16-byte hex/ASCII payload dump.

## API

`new` · `(id, title, Vec<PacketFrame>) → Self`

`set_frames`, `push_frame`, `select_frame`, `set_protocol_filter`, and `set_errors_only` update captured data and active filters. `PacketDissector::format_hex_dump` renders canonical 16-byte hex/ASCII rows.

Event: `FrameSelected`.

Desktop GPU and web use the exact same pure K KUI component.
