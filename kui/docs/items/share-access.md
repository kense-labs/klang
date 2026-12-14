# AccessEditor

Invite collaborators and manage access to a shared resource.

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
kui add share-access
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.share_access;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_share_access::new("share-access");
    kui_share_access::render(state, ui)
}
```

## Interaction

Validate invitations and protect the owner row. Report copy success only after clipboard write.

## API

`new` · `(id, document, url, Vec<Person>, window, cx)`

Pass a document name, share URL and people with typed AccessRole values. Persist invitation, role and link changes via AccessEvent.

Event: `AccessEvent`.

## Motion

The panel and role menu have separate measured disclosures. Their leading gaps shrink with their height instead of jumping on mount/unmount.

Desktop GPU and web use the exact same pure K KUI component.
