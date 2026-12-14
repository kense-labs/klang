# Agent skills

Browse, toggle, install, and author reusable SKILL.md workflows with trigger phrases, 14-day run metrics, and a 4-way creation modal.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add agent-skills`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_skills;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_skills::new("agent-skills");
    kui_agent_skills::render(state, ui)
}
```

## Interaction

J/K or arrows move across skill cards, Space toggles or installs, Enter inspects SKILL.md, N opens New skill, / focuses search, and Esc dismisses.

## API

Primary KUI type: `AgentSkillsScreen` (`kui::components::agent_skills::AgentSkillsScreen`).
Event type: `AgentSkillsEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
