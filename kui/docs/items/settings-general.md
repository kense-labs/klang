# Settings general

Configure workspace icon, display name, URL slug, 2,000-character company context, dirty-state save bar, and name-verified workspace deletion.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add settings-general`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.settings_general;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_settings_general::new("settings-general");
    kui_settings_general::render(state, ui)
}
```

## Interaction

Editing name, slug, or context reveals the Save/Discard bar; Delete workspace requires typing the exact workspace name before confirmation unlocks.

## API

Primary KUI type: `SettingsGeneralScreen` (`kui::components::settings_general::SettingsGeneralScreen`).
Event type: `SettingsGeneralEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
