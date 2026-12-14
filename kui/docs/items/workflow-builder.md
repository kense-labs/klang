# Workflow builder

Author branching AI automations on a zoomable dot-grid canvas with floating Nodes palette, Bezier YES/NO edges, live Run pulse, step inspector, and 5-tab Runs drawer.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add workflow-builder`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.workflow_builder;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_workflow_builder::new("workflow-builder");
    kui_workflow_builder::render(state, ui)
}
```

## Interaction

Press V/C for Select/Comment tools, A to toggle the Nodes palette, + / - / Shift+1 to zoom or fit, R or Cmd+Enter to execute a live test run, and Delete to remove.

## API

Primary KUI type: `WorkflowBuilderScreen` (`kui::components::workflow_builder::WorkflowBuilderScreen`).
Event type: `WorkflowBuilderEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
