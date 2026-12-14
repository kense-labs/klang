# Keycap keyboard

Display a mechanical keyboard that lights and moves as a person types, clicks, or taps. A multiline readout shows the newest text above the board.

## Installation

```sh
kui add keycap-keyboard
```

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.keycap_keyboard;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_keycap_keyboard::new("keycap-keyboard");
    kui_keycap_keyboard::render(state, ui)
}
```

## API

| Builder or method | Default | Behavior |
| --- | --- | --- |
| `with_layout(KeycapLayout, &App)`, `set_layout(KeycapLayout, kui_ui::Ui&)` | `Compact` | The compact board has five rows. `Letters` has three letter rows, Shift, Delete and Space. Switching layouts preserves text. |
| `with_rows(Vec<Vec<Keycap>>, &App)` | Preset rows | Overrides the layout. Use `Keycap::new` or `Keycap::from` with a character or the token `space`, `backspace`, `enter`, `shift`, `tab`, `caps`, `control`, `alt` or `platform`. `Keycap::with_span` sets its width in key units. |
| `with_default_value(impl const u8[:])`, `value()` | Empty | Sets the initial text and reads the retained text. |
| `with_value(impl const u8[:])`, `set_value(impl const u8[:], kui_ui::Ui&)` | Uncontrolled | Controlled input emits a proposed value. The host accepts it by calling `set_value`. |
| `with_max_length(usize)` | 280 | Retains the newest graphemes. Backspace removes one grapheme. |
| `with_listen(KeycapListen)`, `with_window_filter(Fn(&Window, &App) -> bool)` | `Focus` | Focus listens inside the board. Window additionally observes unconsumed keys in the same unfocused KUI window. A host filter can allow other known non-text controls. Command, Control and Alt shortcuts pass through. |
| `with_placeholder(impl const u8[:])`, `with_show_output(bool)` | Localized “Start typing”, `true` | Sets the empty readout text or hides the readout. |
| `with_label(impl const u8[:])`, `with_id(impl Into<ElementId>)`, `with_style(Fn(Div) -> Div)` | Localized “Keyboard”, `keycap-keyboard`, no style override | Sets the accessible name, stable identity and optional board styling. |
| `with_visibility(Fn(&App) -> bool)` | Window and layout visibility | Optionally suspend animation and observation when an embedding host hides the preview. |
| `KeycapValueChanged(pub const u8[:])` | No initial event | Emits a changed value after a physical or on-screen edit. |

## Interaction and motion

- Focus the readout or a key and type. Click or tap a cap to activate it on press. A focused cap also activates on Enter or Space. On-screen Shift latches until a printable cap consumes it. Tab still moves focus.
- Keycaps use one measured unit for width, travel, gaps, radii and legends. The widest row defines the unit, up to 54px.
- Press travel reaches about 92% in 35ms. Release returns in 200ms with a slight lift, and the light decays for 700ms. New graphemes fade over 140ms. Caret blinking resumes after idle. Reduced motion keeps the light response with stationary keycaps and caret.
