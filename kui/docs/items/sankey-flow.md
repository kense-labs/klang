# Sankey flow

Follow quantities through stages that split and merge.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add sankey-flow`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.sankey_flow;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_sankey_flow::new("sankey-flow");
    kui_sankey_flow::render(state, ui)
}
```

## Interaction

Use unique node IDs and forward links. Non-finite, non-positive, missing-node and reverse links are ignored. Set visibility from the host to stop particle frames off screen.

In the upright layout, labels align with the start of each node and stay within its allotted width. Narrow labels may show an ellipsis. Inspect the node or read the flow table for the full name and value.

## API

`set_data` · `(Vec<FlowNode>, Vec<FlowLink>, kui_ui::Ui&)`

`with_unit` appends a suffix to tooltip and table values. Include any desired leading space. `with_total_label` names the summary total. `with_columns` labels the stages. `with_periods` builds the period buttons and selects one by index. `with_period_details` adds date ranges to the summary.

`with_height(f32)` sets the plot height, which defaults to 340px. Below 420px wide the diagram rotates and uses at least 480px. `with_empty_label` sets the message for empty data. `with_value_formatter(impl Fn(f64) -> String + 'static)` customizes the displayed quantities.

`with_particles(bool)` sets the initial particle state, which defaults to enabled. `with_controlled_particles(bool)` makes the Flow toggle emit a request for the host to apply with `set_particles(bool, kui_ui::Ui&)`. `with_particle_toggle(bool)` controls whether the toggle is shown and defaults to `true`.

Tab focuses the first node. Arrow keys navigate the nodes in each stage and select the closest node in the neighboring stage. Home and End go to the first and last nodes. Escape clears the trace. Hover inspects a node or link. On touch, tap to pin it and tap it again to clear it.

Events include `FlowInspect`, `FlowPeriodChange` and `FlowParticlesChange`.

## Motion

Proportional ribbons and nodes transition between datasets on a 0.4s first-reveal spring and a 0.42s data-swap spring. Inspecting a flow fills the traced fraction of each ribbon and node on a 0.26s spring. A source trace uses its series color. A trace starting in a later stage uses a neutral color. Clearing the highlight drains the fill from its current position. Reduced motion applies the trace immediately and hides the particle stream and toggle. Desktop GPU and web use the exact same pure K KUI component.
