# Parallel attempts

Race multiple models or solution strategies on the same task simultaneously — each attempt displays its provider mark, approach, and live `pro_spring_bar` meter, automatically crowns and selects the highest-scoring winner, and lets users inspect diffs or switch the chosen patch.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add parallel-attempts`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.parallel_attempts;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_parallel_attempts::new("parallel-attempts");
    kui_parallel_attempts::render(state, ui)
}
```

## Interaction

The highest-scoring `Done` attempt automatically receives the `Best` badge and soft green active wash while non-selected rows step back softly. Hovering any finished row reveals `Use this one`; clicking any row inspects its unified diff below and (if `Done`) switches the active winner, while `Re-run` replays the live parallel race from `0%`.

## API

Primary KUI type: `ParallelAttempts` (`kui::components::parallel_attempts::ParallelAttempts`).
Supporting types: `ParallelAttempt`, `AttemptStatus`, `find_best_attempt_id`.
Event type: `ParallelAttemptsEvent` (`Pick(ParallelAttempt)`, `Inspect(ParallelAttempt)`, `RaceRestarted`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton rows, and `with_empty(true)` empty states.

## Motion

`pro_spring_bar` grows smoothly with a sweeping specular shine on `Running` rows, rolling summary numbers interpolate completion and spend, and `pro_view_transition` cross-glides the code diff preview when switching attempts; `Theme::reduced_motion` settles races and transitions immediately.

Desktop and web use the same pure-K KUI source.
