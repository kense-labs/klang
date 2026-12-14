# TL;DR toggle

Switch between an article, a host-generated summary and source-linked key points.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add tldr-toggle`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.tldr_toggle;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_tldr_toggle::new("tldr-toggle");
    kui_tldr_toggle::render(state, ui)
}
```

## Interaction

Select a view and length to request a summary. Stop or retry a run; activate a key point to focus its source paragraph. The preview uses sample data and sends nothing.

## API

Set the publisher with `TldrArticle::with_source` and the host-selected summarization model with `TldrToggle::with_model`.

`append_text` · `(u64, &str, kui_ui::Ui&) -> bool`

Handle TldrEvent::Requested and Cancelled in the host. Pass matching request IDs to append_text, append_point, finish or fail; late events from cancelled requests are ignored. Successful results are cached by mode and length.

Event: `TldrEvent`.

## Motion

Content height follows its measured content on a spring; the incoming view fades in and the source highlight fades away. Reduced motion applies the final state immediately.

Desktop GPU and web use the exact same pure K KUI component.
