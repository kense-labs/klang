# Settings preferences

Choose default chat and image models with an interactive Auto Model Wheel, UI language, System/Light/Dark appearance, chat tools, instructions, and memory.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add settings-preferences`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.settings_preferences;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_settings_preferences::new("settings-preferences");
    kui_settings_preferences::render(state, ui)
}
```

## Interaction

Switch System, Light, and Dark appearance pills, toggle Beta actions, custom instructions, and memory with capsule switches, or forget individual memories.

## API

Primary KUI type: `SettingsPreferencesScreen` (`kui::components::settings_preferences::SettingsPreferencesScreen`).
Event type: `SettingsPreferencesEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
