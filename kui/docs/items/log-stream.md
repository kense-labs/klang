# LogStream

Explore multi-source logs with live search, severity chips, tail follow, and structured details.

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
kui add log-stream
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.log_stream;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_log_stream::new("log-stream");
    kui_log_stream::render(state, ui)
}
```

## Interaction

Filter entries by source from the left directory, toggle severity levels (`All`, `ERROR`, `WARN`, `INFO`, `DEBUG`), search live keywords or tags, toggle tail follow with the capsule Switch, and click any log row to inspect its structured fields.

## API

`new` · `(id, title, Vec<LogEntry>, kui_ui::Ui&) → Self`

`with_sources`, `set_entries`, `push_entry`, `set_sources`, `set_level_filter`, and `set_source_filter` control the stream.

Event: `LogEntrySelected`.

Desktop GPU and web use the exact same pure K KUI component.
