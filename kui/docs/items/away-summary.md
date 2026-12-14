# Away summary

Catch up on what an agent finished, failed on, or needs from you right where you left off in a chat thread, and fold it into a quiet one-line divider with `"Got it"`.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add away-summary`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.away_summary;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_away_summary::new("away-summary");
    kui_away_summary::render(state, ui)
}
```

## Interaction

Updates are grouped automatically with `Needs you` first, then `Failed`, then `Done`, each carrying one direct action (`Approve`, `Retry`, `View`). Resolving an item updates it in place so rows below never jump. Click `Show N more` to expand overflow updates, click `Got it` (or press `Escape`) to fold the card into a quiet one-line thread divider, and click the divider pill at any time to reopen it.

## API

Primary KUI type: `AwaySummary` (`kui::components::away_summary::AwaySummary`).
Event type: `AwaySummaryEvent`.

Supports `AwayItemKind` (`NeedsYou`, `Failed`, `Done`), `AwayTimeStyle` (`Duration`, `Clock`), optional surrounding thread chrome (`with_thread_chrome(bool)`), light/dark `Theme` modes, and bilingual `UiLanguage`.

## Motion

`Needs you` target markers breathe gently while awaiting input, `pro_fold` glides smoothly between the expanded card and the one-line thread divider (as well as overflow rows), and `Theme::reduced_motion` freezes continuous pulses.

Desktop and web use the same pure-K KUI source.
