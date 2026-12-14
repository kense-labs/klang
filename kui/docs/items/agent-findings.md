# Agent findings

Display a parallel audit or verification swarm with calm per-agent progress bars on top and a live feed where newly uncovered `Critical`, `Warning`, and `Note` findings slide smoothly into view.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-findings`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_findings;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_findings::new("agent-findings");
    kui_agent_findings::render(state, ui)
}
```

## Interaction

- Click or focus any agent row (`Enter` / `Space`) to filter `LATEST FINDINGS` to that agent alone; click again or dismiss the filter chip to show all agents.
- Click any finding row in the bottom feed to inspect its remediation note (`pro_fold`) and emit `AgentFindingsEvent::OpenFinding`.
- Use `Next check` or the header replay button to step or replay live discovery progression.

## API

Primary KUI type: `AgentFindings` (`kui::components::agent_findings::AgentFindings`).
Supporting types: `FindingAgent`, `FindingAgentStatus`, `Finding`, `FindingSeverity`, `format_relative_age`.
Event type: `AgentFindingsEvent` (`OpenFinding`, `FilterAgent`, `FindingDiscovered`, `ResetRun`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton rows, and `with_empty(true)` empty states.

## Motion

`pro_spring_bar` smoothly advances each agent's check meter, `pro_rolling_number` rolls header severity counts, and newly discovered findings glide into the feed via `PhaseClock` + `pro_spring_f32`; `Theme::reduced_motion` disables continuous progression and transitions.

Desktop and web use the same pure-K KUI source.
