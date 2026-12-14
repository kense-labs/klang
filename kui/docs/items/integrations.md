# Integrations

Connect 22 multicolor SaaS tools across Popular, Google, and Communication groups with verified badges, OAuth scope switches, and webhook status inspector.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add integrations`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.integrations;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_integrations::new("integrations");
    kui_integrations::render(state, ui)
}
```

## Interaction

Press / to search integrations, Space to connect or disconnect, J/K + Enter or I to open the OAuth scope inspector, and + Request to suggest a connector.

## API

Primary KUI type: `IntegrationsScreen` (`kui::components::integrations::IntegrationsScreen`).
Event type: `IntegrationsEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
