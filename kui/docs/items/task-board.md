# Task board

Organize engineering sprint work across Kanban columns with live search, label filter chips, a capsule compact density switch, drag-and-drop card moves, inline quick-add forms, and a slide-over task detail drawer.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add task-board`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.task_board;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_task_board::new("task-board");
    kui_task_board::render(state, ui)
}
```

## Interaction

Drag any task card across Backlog, Todo, In Progress, and Done (or use the inline arrow buttons and status radio buttons inside the detail drawer). Click `+` at the bottom of any column to add a task inline, toggle label chips or search to filter, flip the Compact switch to condense cards, and press Escape to close the detail drawer.

## API

Primary KUI type: `TaskBoardBlock` (`kui::components::task_board::TaskBoardBlock`).
Event type: `TaskBoardEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile horizontal board scrolling.

## Motion

Drop indicator lines highlight landing positions during pointer drag, inline quick-add cards fold smoothly, and the task detail drawer slides in with presence physics while respecting Theme::reduced_motion.

Desktop and web use the same pure-K KUI source.
