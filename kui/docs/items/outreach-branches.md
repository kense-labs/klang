# Outreach branches

Render three rounded S-curve branches carrying pastel light pulses from a single source node into Gmail, Slack, and Notion tiles.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add outreach-branches`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.outreach_branches;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_outreach_branches::new("outreach-branches");
    kui_outreach_branches::render(state, ui)
}
```

## Interaction

Hover or click any destination tile to focus that branch and fire an immediate light pulse down its curve; click the top source dot to broadcast pulses down all three branches simultaneously.

## API

Primary KUI type: `OutreachBranches` (`kui::components::outreach_branches::OutreachBranches`).
Event type: `OutreachBranchesEvent` (`kui::components::outreach_branches::OutreachBranchesEvent`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_channels(...)`, `with_playing(...)`, `with_focused_branch(...)`, `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

Four nested gradient-tapered pulse layers travel down the left, center, and right Bezier branches on a staggered `3.4s` loop (`0s`, `0.95s`, `1.85s` offsets) and split cleanly around both halves of each destination tile perimeter as the card glows; `Theme::reduced_motion` freezes the resting pastel rim and ambient glow immediately.

Desktop and web use the same pure-K KUI source.
