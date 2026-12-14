# App shell

Frame multi-column AI and product workspaces with a collapsible sidebar, command search, and tabbed work area.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add app-shell`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.app_shell;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_app_shell::new("app-shell");
    kui_app_shell::render(state, ui)
}
```

## Interaction

Press Cmd+K for command search, drag column splitters to resize, double-click a splitter to reset width, and fold either rail from its header.

## API

Primary KUI type: `AppShell` (`kui::components::app_shell::AppShell`).
Event type: `AppShellEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Sidebar and work-area drawers adapt cleanly below 860px and 680px; reduced motion disables过渡 sweeps and snaps layout changes.

Desktop and web use the same pure-K KUI source.
