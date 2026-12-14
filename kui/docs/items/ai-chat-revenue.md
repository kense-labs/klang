# AI chat revenue

Answer revenue questions in chat with KPI cards, an interactive 13-week YoY area chart with range brush follow-ups, regional splits, and Q4 forecast.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add ai-chat-revenue`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.ai_chat_revenue;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_ai_chat_revenue::new("ai-chat-revenue");
    kui_ai_chat_revenue::render(state, ui)
}
```

## Interaction

Drag or Shift+Left/Right across weeks to brush-select a range and ask a scoped follow-up, toggle Weekly/Monthly capsule pills, and open Stripe/HubSpot sheets.

## API

Primary KUI type: `AiChatRevenueScreen` (`kui::components::ai_chat_revenue::AiChatRevenueScreen`).
Event type: `AiChatRevenueEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
