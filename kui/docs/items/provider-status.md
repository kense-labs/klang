# Provider status

Show host-provided provider health and incident history.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add provider-status`; replace `kui::` imports below with `ui::`.

## Usage

Use `with_open_incident(id)` to show an incident from the initial snapshot. The provider ID must identify a row with an incident.

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.provider_status;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_provider_status::new("provider-status");
    kui_provider_status::render(state, ui)
}
```

## Interaction

The host owns data, polling, visibility and opening incident URLs. The example uses simulated data.

## API

`set_providers` · `(Vec<ProviderStatusItem>, kui_ui::Ui&)`

On Refresh capture current_request and return using set_providers_for or set_error_for; these ignore older and settled checks. Legacy unscoped setters require host-side stale-response filtering. The host drives set_remaining_seconds.

Event: `ProviderStatusEvent`.

## Motion

Incident details use a 240 ms spring and measured height; reduced motion shows the final state. Visual and touch verification are pending.

Desktop GPU and web use the exact same pure K KUI component.
