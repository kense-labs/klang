# Glow keyboard

Render a self-typing AI chat input floating above a frosted glass keyboard where every keystroke sends a glowing color wave up a gradient floor.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add glow-keyboard`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.glow_keyboard;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_glow_keyboard::new("glow-keyboard");
    kui_glow_keyboard::render(state, ui)
}
```

## Interaction

Types through three prompts with uneven human cadence, holding `Shift` (`⇧`) for capitals, correcting a typo with `⌫`, and submitting with `↩`. Clicking the input or pressing any key switches immediately into interactive user typing: every clicked or typed key depresses its drawn glass keycap, flashes the composer halo at the matching horizontal spot, and sends a color wave rising out of the floor. Pressing `Escape` on an empty field resumes the demo.

## API

Primary KUI type: `GlowKeyboard` (`kui::components::glow_keyboard::GlowKeyboard`).
Event type: `GlowKeyboardEvent` (`Submit(const u8[:])`, `Change(const u8[:])`, `DemoPaused(bool)`).

Supports light and dark `Theme` modes, custom prompt sequences (`with_prompts`), custom placeholder and stage background (`with_placeholder`, `with_background`), bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and `11 : 6` responsive container scaling.

## Motion

Two separable-Gaussian-blurred gradient layers—an orange-magenta-blue crest and a `plus-lighter` light crest—drift harmonically while localized Gaussian wave plumes surge upward from each depressed keycap; `Theme::reduced_motion` freezes floor motion and demo auto-typing while keeping manual typing responsive.

Desktop and web use the same pure-K KUI source.
