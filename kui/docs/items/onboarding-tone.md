# Onboarding tone

Configure assistant display name, voice tone, reply length, and human escalation email while previewing live test-chat replies on the right.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add onboarding-tone`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.onboarding_tone;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_onboarding_tone::new("onboarding-tone");
    kui_onboarding_tone::render(state, ui)
}
```

## Interaction

Arrow keys cycle Friendly/Neutral/Formal tone and Short/Balanced/Detailed length radios, toggle human handover with the capsule switch, and validate email.

## API

Primary KUI type: `OnboardingToneScreen` (`kui::components::onboarding_tone::OnboardingToneScreen`).
Event type: `OnboardingToneEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
