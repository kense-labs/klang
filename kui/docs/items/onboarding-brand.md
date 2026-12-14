# Onboarding brand

Capture company name and short aliases on Step 2 while updating the live assistant monogram, workspace title, and conversation chart on the right.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add onboarding-brand`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.onboarding_brand;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_onboarding_brand::new("onboarding-brand");
    kui_onboarding_brand::render(state, ui)
}
```

## Interaction

Type a company name or comma-separated aliases and press Enter to add, Backspace to pop the last alias, and Continue when at least one name is set.

## API

Primary KUI type: `OnboardingBrandScreen` (`kui::components::onboarding_brand::OnboardingBrandScreen`).
Event type: `OnboardingBrandEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
