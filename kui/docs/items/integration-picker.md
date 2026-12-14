# Integration picker

Two-pane integrations page of a command menu — live search, a grouped list of SaaS services with connected dots, and a detail inspector with `Workspace` and `Personal` OAuth connection tiles.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add integration-picker`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.integration_picker;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_integration_picker::new("integration-picker");
    kui_integration_picker::render(state, ui)
}
```

## Interaction

Use `↑` / `↓` to move across `Connected` and `Available` services, `Enter` to toggle the selected service, `⌘/` to focus the search input, `←` in an empty search box to go back, or toggle `Workspace` and `Personal` OAuth cards independently.

## API

Primary KUI type: `IntegrationPicker` (`kui::components::integration_picker::IntegrationPicker`).
Event type: `IntegrationPickerEvent`.

Customize services with `with_services(Vec<PickerService>)`, product branding with `with_app_name`, initial selection with `with_selected`, and navigation chrome with `with_back_button`. Supports light and dark `Theme` modes, bilingual `UiLanguage`, responsive stacking below `560px`, `with_loading(true)`, and `with_empty(true)`.

## Motion

A spring-driven selection pill glides across `Connected` and `Available` sections, detail swaps lift smoothly on selection changes, and connected services radiate a calm outward ring around the Kense + Brand tiles. `Theme::reduced_motion` freezes ambient rings and snaps transitions immediately.

Desktop and web use the same pure-K KUI source.
