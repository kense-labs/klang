# Vector search

Explain a host-supplied vector search result with an illustrative projection.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add vector-search`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.vector_search;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_vector_search::new("vector-search");
    kui_vector_search::render(state, ui)
}
```

## Interaction

The host supplies documents, projection coordinates, links, result order and scores. Coordinates are illustrative and do not calculate real similarity.

## API

`set_snapshot` · `(VectorSearchSnapshot, kui_ui::Ui&)`

Use stage buttons or set_stage to inspect, set_paused for playback, and set_visible to stop off-screen animation.

Event: `VectorStageChanged, VectorPlaybackChanged`.

## Motion

The isometric illustration progresses through embedding, indexing, query and results. The panel below the grid shows counters, a sample of the supplied projection coordinates and the host's ranked results. Reduced motion shows a still frame.

Desktop GPU and web use the exact same pure K KUI component.
