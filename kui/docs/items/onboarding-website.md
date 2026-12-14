# Onboarding website

Collect company website, docs, and help-center domains as chips on the left while each domain lands live in the assistant Knowledge table on the right.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add onboarding-website`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.onboarding_website;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_onboarding_website::new("onboarding-website");
    kui_onboarding_website::render(state, ui)
}
```

## Interaction

Enter, comma, or space normalizes and adds a domain chip, Backspace on an empty field removes the last chip, and Enter on an empty field continues.

## API

Primary KUI type: `OnboardingWebsiteScreen` (`kui::components::onboarding_website::OnboardingWebsiteScreen`).
Event type: `OnboardingWebsiteEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
