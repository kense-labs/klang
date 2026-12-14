# Integration settings

Configure a connected SaaS service with a master sync switch, masked/revealable API key, live domain validation, searchable timezone picker, and an animated dirty-state save bar.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add integration-settings`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.integration_settings;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_integration_settings::new("integration-settings");
    kui_integration_settings::render(state, ui)
}
```

## Interaction

Toggle the capsule `pro_switch` to pause or resume sync, reveal or mask the API key `Editor`, copy or regenerate the key, type into `Site address` for real-time green/red domain validation, search and select a reporting timezone (`Escape` closes the popover), and confirm or revert edits from the `Discard` / `Save changes` footer.

## API

Primary KUI type: `IntegrationSettings` (`kui::components::integration_settings::IntegrationSettings`).
Event type: `IntegrationSettingsEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_provider(...)`, `with_name(...)`, `with_count(...)`, `with_meta(...)`, `with_site_hint(...)`, `with_values(...)`, `with_time_zones(...)`, `with_loading(true)`, and `with_empty(true)`.

## Motion

Toggling the master switch folds or reveals the configuration fields via `pro_fold`, editing any value slides the `Discard` / `Save changes` footer in and out via `pro_presence`, and `Theme::reduced_motion` settles both transitions immediately.

Desktop and web use the same pure-K KUI source.
