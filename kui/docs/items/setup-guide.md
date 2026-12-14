# Setup guide

Collapsible onboarding panel with a spring progress bar, `"3 of 7 completed"` step counter, animated check-mark drawing, smooth strikethrough titles, and per-step action buttons.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add setup-guide`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.setup_guide;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_setup_guide::new("setup-guide");
    kui_setup_guide::render(state, ui)
}
```

## Interaction

Press `Tab` to move across header buttons, group disclosures, task checkboxes, and per-step action buttons. Press `Enter` or `Space` to fold/unfold a group or check/uncheck a step; completing all steps in a group automatically folds it away and opens the next incomplete group.

## API

Primary KUI type: `SetupGuide` (`kui::components::setup_guide::SetupGuide`).
Event type: `SetupGuideEvent`.

Customize sections and tasks with `with_groups(Vec<SetupGroup>)`, `SetupTask::new(id, label).with_action(cta).with_done(bool)`, `with_title`, `with_minimized`, `with_edit_button`, and `with_close_button`. Supports light and dark `Theme` modes, bilingual `UiLanguage`, `with_loading(true)`, and `with_empty(true)`.

## Motion

Checking off a task draws its vector check mark progressively inside an accent disc while sweeping a `1px` strikethrough across the title; `pro_spring_bar` advances overall progress and `pro_fold` smoothly expands or collapses task groups. `Theme::reduced_motion` completes transitions immediately.

Desktop and web use the same pure-K KUI source.
