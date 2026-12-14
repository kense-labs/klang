# Button

Small, medium and large buttons use the host theme’s radius.md (8px by default). The medium button is 44px high.

## When to use

Use for primary actions, secondary actions, ghost actions, and destructive confirms in a KUI app.

## When not to use

Do not use for navigation that should be a link. Do not build a parallel button if this item fits.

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
kui add button
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.button.button;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    kui::button(ui, "save", "Save")
        .variant(kui::ButtonVariant.Primary)
        .size(kui::ButtonSize.Md)
        .render()
}
```

## API

| Builder | Default | Notes |
| --- | --- | --- |
| `new(id)` | required | Stable `ElementId` |
| `label` | `""` | Visible text |
| `primary` / `secondary` / `ghost` / `danger` | `primary` | Variant |
| `with_size` | `Md` | `Sm` / `Md` / `Lg` |
| `disabled` | `false` | Blocks clicks |
| `loading` | `false` | Spinner; retains focus and blocks activation |
| `on_click` | none | Click handler |
| `render()` | — | Renders the button with KUI theme tokens |

## Keyboard

Activate with Enter and Space when focused.

## Accessibility

The label is the accessible name. Keep `disabled` aligned with non-interactivity.

## Motion

Press feedback should use `MOTION.snappy` (~0.97 scale) and collapse when `Theme.reduced_motion` is true. Primary disabled uses 52% opacity; secondary/danger/ghost keep shape and mute the label.

## Platforms

Works on native desktop and WASM web. Do not add host-only APIs without `cfg`. See `docs/PLATFORMS.md`.

## Notes for AI

This is a **KUI** registry item. Prefer `kui add button` over rewriting. Customize through theme tokens and public builders.
