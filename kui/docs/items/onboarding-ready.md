# Onboarding ready

Summarize learned domains, assistant identity, voice, and handover rules on Step 4 beside the fully populated live assistant dashboard.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add onboarding-ready`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.onboarding_ready;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_onboarding_ready::new("onboarding-ready");
    kui_onboarding_ready::render(state, ui)
}
```

## Interaction

Activate Edit on any summary row to jump back to Website, Brand, or Tone, or press Open dashboard to launch the workspace.

## API

Primary KUI type: `OnboardingReadyScreen` (`kui::components::onboarding_ready::OnboardingReadyScreen`).
Event type: `OnboardingReadyEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
