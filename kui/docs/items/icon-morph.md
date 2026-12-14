# Icon morph

Eight reversible icon pairs, including playback, alerts, details and likes. The sun/moon button switches over 160ms between a light sun tile and a dark moon tile in either page theme.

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
kui add icon-morph
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.icon_morph;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_icon_morph::new("icon-morph");
    kui_icon_morph::render(state, ui)
}
```

Mount the entity as a KUI child. Enter, Space or a tap toggles the pair. Fast reversals continue from the current stroke positions.

Each pair has its own stroke or fill motion. Rapid reversals continue from the current position; narrow screens use two columns.

## Interface

The control uses the theme’s `radius.md` (8px by default).

- Event: `MorphChanged(bool)`.
- API: `set(on, cx) / with_captions([S; 2])`.
- Implementation: `registry/src/components/icon_morph.rs`.
- Preview: [English](/en/kui/components/icon-morph/) · [中文](/kui/components/icon-morph/).
