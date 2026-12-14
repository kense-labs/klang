# Judge bracket

LLM-as-a-judge single-elimination tournament bracket (`Quarterfinal -> Semifinal -> Final`) pairing two candidate completions at a time, fading eliminated contenders onto dashed bracket arms, lighting the champion's full path through the bracket, and opening any match's two completions side by side with rubric scores and the judge's reasoning below.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add judge-bracket`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.judge_bracket;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_judge_bracket::new("judge-bracket");
    kui_judge_bracket::render(state, ui)
}
```

## Interaction

Click any match in `Quarterfinal`, `Semifinal`, or `Final` (or navigate across rounds and matches with the arrow keys) to open both contenders' completions side by side below with rubric scores (`/ 10`) and the judge model's verdict sentence. Use `Next match` or `Auto`/`Pause` to step through the bracket, and click `Use champion` (or `Use <winner>`) to accept the preferred completion. Press `Escape` to follow live judging again.

## API

Primary KUI type: `JudgeBracket` (`kui::components::judge_bracket::JudgeBracket`).
Event type: `JudgeBracketEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_title(...)`, `with_task(...)`, `with_judge(...)`, `with_contenders(...)`, `with_verdicts(...)`, `with_decided_count(...)`, `with_live(...)`, `with_loading(true)`, and `with_empty(true)`.

## Motion

Both contenders in the match currently under evaluation shimmer via `pro_shimmer_text`; eliminated slots dim flat onto dashed arms; and once the Final concludes, a glowing blue `pro_connector_pulse` highlights the champion's full bracket path from Round 1 to the trophy-badged Final slot. Respects `Theme::reduced_motion` and stacks cleanly below `600px`.

Desktop and web use the same pure-K KUI source.
