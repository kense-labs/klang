# Integration flow

Render integration pills rotating along a dashed elliptical arc and beaming animated light pulses into a central Kense analysis hub.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add integration-flow`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.integration_flow;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_integration_flow::new("integration-flow");
    kui_integration_flow::render(state, ui)
}
```

## Interaction

Self-playing `2400 : 1490` stage loop: hovering any orbiting integration pill illuminates its curved inward beam and reveals its color mark; clicking or pressing `Enter` / `Space` pauses or resumes playback (`IntegrationFlowEvent::PausedChanged`).

## API

Primary KUI type: `IntegrationFlow` (`kui::components::integration_flow::IntegrationFlow`).
Supporting item type: `IntegrationItem`.
Event type: `IntegrationFlowEvent` (`PausedChanged(bool)`, `Select(const u8[:])`).

Supports light and dark `Theme` modes, custom integration lists (`with_items`), custom stage and bottom-fade colors (`with_background`, `with_fade_color`), bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states. Uses the Kense mark inside the central hub.

## Motion

Integration capsules advance slot by slot (`0.9s` eased arc transition) along a dashed elliptical `PathBuilder` orbit; at the center slot, each capsule charges up and sweeps a glowing `1.1s` pulse into the Kense hub over a `16s` breathing coral radial backdrop. `Theme::reduced_motion` holds the active center state and beam steady.

Desktop and web use the same pure-K KUI source.
