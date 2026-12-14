# Multi-region failover

Visualize host-provided regional health and traffic shifts.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add multi-region-failover`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.multi_region_failover;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_multi_region_failover::new("multi-region-failover");
    kui_multi_region_failover::render(state, ui)
}
```

## Interaction

The host owns health and requests. Only resolve a matching request ID; failure preserves the prior snapshot, and stale responses are ignored.

## API

`resolve` · `(u64, Result<FailoverSnapshot, const u8[:]>, kui_ui::Ui&)`

Stage buttons request a phase; call resolve after the asynchronous operation, and set_visible to stop off-screen motion. The demo intentionally fails the first failover request to exercise retry.

Event: `FailoverRequest`.

## Motion

Confirmed weights interpolate, particles pause when hidden or reduced motion is enabled. The reference's detailed 2.5D scene is not yet reproduced, and visual, touch and screen-reader validation remain pending.

Desktop GPU and web use the exact same pure K KUI component.
