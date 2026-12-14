# Reasoning summary

Summarize how an agent spent its thinking time on a single answer — featuring a twinkling `pro_agent_avatar`, live reasoning clock, multi-segment cognitive bar (`Search`, `Read`, `Plan`, `Verify`), cross-linked hover highlighting, clickable model effort/token/cost disclosures, and collapsible `pro_fold` source and step traces.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add reasoning-summary`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.reasoning_summary;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_reasoning_summary::new("reasoning-summary");
    kui_reasoning_summary::render(state, ui)
}
```

## Interaction

Hovering any bar segment, cognitive kind pill, or model row highlights all associated segments, kinds, and models while softly fading unrelated items. Clicking a model row opens its `pro_fold` disclosure showing provider, effort, input/output tokens, USD cost, and router rationale. Clicking `Searched N sources` or `N steps` in the footer smoothly unfolds the searched sources or step trace list.

## API

Primary KUI type: `ReasoningSummary` (`kui::components::reasoning_summary::ReasoningSummary`).
Supporting types: `ReasonStep`, `ReasonKind`, `ReasonModel`, `EffortLevel`, `ReasonSource`.
Event type: `ReasoningSummaryEvent` (`ModelToggled`, `SourcesToggled`, `StepsToggled`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

While reasoning is active, `pro_agent_avatar` twinkles in a diagonal wave, the active bar segment grows with a sweeping specular shine, and `pro_fold` discloses model telemetry, sources, and step traces smoothly; `Theme::reduced_motion` disables continuous shimmers and twinkles.

Desktop and web use the same pure-K KUI source.
