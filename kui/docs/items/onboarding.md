# Onboarding

Guide new workspaces through a 4-step in-app setup checklist covering workspace profile, tool connections, team invites, and starter agent templates.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add onboarding`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.onboarding;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_onboarding::new("onboarding");
    kui_onboarding::render(state, ui)
}
```

## Interaction

Press 1-4 or [ / ] to move between steps, toggle tool switches in place, press Enter or Space to add invite chips, and Backspace to remove the last chip.

## API

Primary KUI type: `OnboardingScreen` (`kui::components::onboarding::OnboardingScreen`).
Event type: `OnboardingEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
