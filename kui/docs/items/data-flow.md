# Data flow

Illustrate how host-provided sources feed a processing step and destinations.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add data-flow`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.data_flow;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_data_flow::new("data-flow");
    kui_data_flow::render(state, ui)
}
```

## Interaction

The host supplies the processed count and service state; the illustration never generates real records. Use stable node IDs and destination shares between zero and one.

## API

`with_node_icon` · `(impl const u8[:], Glyph) -> Self`. Associates a KUI glyph with a node ID. Nodes display their text by default.

`with_node_mark` · `(impl const u8[:], impl Fn() -> kui_ui::El + 'static) -> Self`. Supplies decorative artwork for a node. The label and description continue to name the node for assistive technology.

`set_snapshot` · `(DataFlowSnapshot, kui_ui::Ui&)`

Use arrows, Home and End to inspect nodes; set_visible stops off-screen animation and set_paused controls illustration playback. The demo uses explicitly labelled sample data.

Event: `DataFlowInspect, DataFlowPlaybackChanged`.

## Motion

Hollow source markers become solid destination markers, with reduced motion showing a still frame. Detailed path motion, accessibility and device behavior still require verification.

Desktop GPU and web use the exact same pure K KUI component.
