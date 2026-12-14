# Response stream

Render one streamed agent answer across every state it passes through—words arriving smoothly, stopped and continued from the exact word index, failed mid-sentence and retried from that point, and completed—with steer and queued message chips displayed cleanly above the answer.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add response-stream`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.response_stream;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_response_stream::new("response-stream");
    kui_response_stream::render(state, ui)
}
```

## Interaction

Press `Esc` (or `Stop`) while streaming to pause on the exact word index, then press `Continue` to resume without repeating earlier text. Switch states in the interactive bar (or call `fail_stream` / `retry_from_failure`) to test mid-sentence failure recovery, inject a steer chip (`Inject steer`) to watch an inline bend divider land in the answer, or `Copy` and `Regenerate` once `Done`.

## API

Primary KUI type: `ResponseStream` (`kui::components::response_stream::ResponseStream`).
Event type: `ResponseStreamEvent`.

Pass `.with_controls(false)` when embedding the standalone answer without the interactive simulation bar. Supports fenced code blocks, light/dark `Theme` modes, bilingual `UiLanguage`, loading skeletons, and empty states.

## Motion

Arriving words fade in over `180ms` beside a breathing blue caret and diagonal pixel-mark wave; `Theme::reduced_motion` renders steady text and caret immediately.

Desktop and web use the same pure-K KUI source.
