# Live session

Work alongside a team of agents in real time with a live conversation stream, steer composer, step-by-step plan, and shared context window.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add live-session`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.live_session;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_live_session::new("live-session");
    kui_live_session::render(state, ui)
}
```

## Interaction

Select any agent chip at the top (`Orchestrator`, `Researcher`, `Writer`, or `You`) to fade unrelated turns in the conversation stream and unrelated steps in the right-hand plan simultaneously; press `Escape` or `Everyone` to restore the full view. Send a steer note or `@mention` from the bottom composer, click any shared file chip to inspect its contents, or click `Compact` to reclaim context window tokens.

## API

Primary KUI type: `LiveSessionBlock` (`kui::components::live_session::LiveSessionBlock`).
Event type: `LiveSessionEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation (`894px` down to `390px`).

## Motion

Twinkling 3x3 pixel avatars (`pro_agent_avatar`), sliding filter pills (`pro_pill_indicator`), active-step text shimmer (`pro_shimmer_text`), and rolling context token counts (`pro_rolling_number`) follow KUI motion curves and respect `Theme::reduced_motion`.

Desktop and web use the same pure-K KUI source.
