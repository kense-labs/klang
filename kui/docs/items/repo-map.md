# Repo map

Render a codebase as a proportional folder-and-file treemap with live coding agents — active edits fill tiles from the bottom up in the agent's color with a sweeping sheen, read-only inspections draw a dashed perimeter, two agents editing one file blink orange, and clicking any agent isolates its touched files.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add repo-map`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.repo_map;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_repo_map::new("repo-map");
    kui_repo_map::render(state, ui)
}
```

## Interaction

Hovering any file tile (or walking tiles with `ArrowLeft`, `ArrowRight`, `ArrowUp`, `ArrowDown`, `Home`, or `End`) opens a floating file inspector showing full path, LOC, active agent tasks, diff stats, and concurrent write warnings. Clicking any agent pill in the top bar isolates its edited and occupied files while fading untouched regions (`Escape` clears). Clicking `Step agents` advances agents onto their next target files.

## API

Primary KUI type: `RepoMap` (`kui::components::repo_map::RepoMap`).
Supporting types: `RepoFile`, `RepoEdit`, `RepoAgent`, `RepoAction`.
Event type: `RepoMapEvent` (`AgentIsolated`, `FileSelected`, `AgentsStepped`).

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, and `with_empty(true)` empty states.

## Motion

Agent pixel avatars glide smoothly across file tiles via `pro_spring_f32` when hopping, newly entered edit tiles fill from the bottom up with a sweeping sheen, and concurrent edit conflicts pulse orange; `Theme::reduced_motion` settles positions and fills immediately without blinking.

Desktop and web use the same pure-K KUI source.
