# Approval card

Ask a person before an agent executes a consequential action, with a risk badge, recipient preview, pausing countdown ring, and resolved-row morph.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add approval-card`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.approval_card;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_approval_card::new("approval-card");
    kui_approval_card::render(state, ui)
}
```

## Interaction

Hovering or focusing anywhere on the card pauses the live expiration countdown and circular progress ring on `Approve` so the user is never rushed mid-read. Press `⌘↵` (`Ctrl+Enter` on Windows/Linux) or click `Approve` to confirm, press `Escape` or `Deny` to reject, check `Always allow this action` to persist trust, or click `Undo` on the resolved row to return to the pending prompt.

## API

Primary KUI type: `ApprovalCard` (`kui::components::approval_card::ApprovalCard`).
Event type: `ApprovalCardEvent`.

Supports `ApprovalRisk` (`Low`, `Medium`, `High`), `ApprovalActionsPlacement` (`Tray`, `Card`), optional `with_editable(true)` inline field editing, light/dark `Theme` modes, bilingual `UiLanguage`, and responsive layouts down to `320px`.

## Motion

On `Approve`, `Deny`, or countdown expiration, `pro_fold` smoothly collapses the pending surface into a compact `48px` resolved status row while `Theme::reduced_motion` switches states cleanly without sweep overhead.

Desktop and web use the same pure-K KUI source.
