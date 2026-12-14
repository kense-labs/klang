# Settings members

Manage workspace seats, active members, pending invites, teams, bulk selection actions, role/plan pickers, CSV export, and verified domain auto-join.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add settings-members`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.settings_members;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_settings_members::new("settings-members");
    kui_settings_members::render(state, ui)
}
```

## Interaction

Filter by search or Role, invite new emails with Owner/Admin/Member/Guest roles, toggle @acme.com domain auto-join, and switch Members, Invites, and Teams.

## API

Primary KUI type: `SettingsMembersScreen` (`kui::components::settings_members::SettingsMembersScreen`).
Event type: `SettingsMembersEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
