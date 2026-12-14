# Settings security

Configure verified email domains, domain auto-join, SAML SSO identity provider metadata, 2FA enforcement, session duration, CIDR IP allowlist, and global sign-out.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add settings-security`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.settings_security;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_settings_security::new("settings-security");
    kui_settings_security::render(state, ui)
}
```

## Interaction

Add and verify domains to unlock Join by domain and SAML SSO switches, copy Audience/ACS URLs, validate IPv4/IPv6 CIDR ranges, and confirm Sign out everyone.

## API

Primary KUI type: `SettingsSecurityScreen` (`kui::components::settings_security::SettingsSecurityScreen`).
Event type: `SettingsSecurityEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Interactive transitions, live status indicators, and skeleton sweeps follow KUI motion curves and respect Theme::reduced_motion. Responsive breakpoints adapt columns, toolbars, and side inspectors cleanly from full desktop down to 390px mobile viewports.

Desktop and web use the same pure-K KUI source.
