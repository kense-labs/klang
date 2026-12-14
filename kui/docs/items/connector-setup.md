# ConnectionWizard

Connect an external service and track the setup state.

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
kui add connector-setup
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.connector_setup;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_connector_setup::new("connector-setup");
    kui_connector_setup::render(state, ui)
}
```

## Interaction

Report authorization and sync progress using the active ticket; disconnect requires confirmation.

## API

`progress` · `(service, ticket, ConnectionState, cx)`

Service carries granted scopes and ConnectionState. Return progress with its service ID and original request ticket.

Event: `ConnectionAction`.

## Motion

Scopes and disconnect confirmation expand on a 240ms spring. The 2px sync line follows real progress samples over 160ms.

Desktop GPU and web use the exact same pure K KUI component.
