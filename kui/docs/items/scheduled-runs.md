# Scheduled runs

Pack queued agent tasks across a week of quota-capped execution sessions — small tasks fill remaining session gaps without splitting, oversized tasks (`> 100%`) split cleanly across adjacent windows respecting `min_piece`, and cards stagger smoothly into place with interactive task addition, manual placement, and agent filtering.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add scheduled-runs`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.scheduled_runs;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_scheduled_runs::new("scheduled-runs");
    kui_scheduled_runs::render(state, ui)
}
```

## Interaction

Toggle between `Auto` (automatic gap-filling and multi-session splitting) and `Manual` (keeping unbooked tasks in the left `To schedule` stack). Clicking any movable card selects it and highlights all upcoming sessions with room while striping full or past sessions; clicking a highlighted session books or moves the task into that window. Clicking agent logos in the header isolates that runner's tasks, `+ Add task` appends a new queued task, and `Rebalance` repacks all unbooked work.

## API

Primary KUI type: `ScheduledRuns` (`kui::components::scheduled_runs::ScheduledRuns`).
Supporting types: `ScheduledTask`, `ScheduledPart`, `ScheduleDay`, `SessionSlot`, `ScheduleMode`, `WeekPlan`, `plan_week`.
Event type: `ScheduledRunsEvent` (`ModeChanged`, `Scheduled`, `TaskPlaced`, `TaskAdded`, `AgentFiltered`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

`PhaseClock` and `pro_ease` stagger placed task cards smoothly from the stack into their target session slots while `pro_spring_bar` animates each session's bottom usage meter; `Theme::reduced_motion` settles cards and quota bars immediately.

Desktop and web use the same pure-K KUI source.
