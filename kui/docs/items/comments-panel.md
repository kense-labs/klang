# Comments panel

Collaborate across human and AI threads with sliding filter tabs, runnable `/edit` slash commands, `@mention` pills, resolve transitions, and an inline composer.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add comments-panel`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.comments_panel;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_comments_panel::new("comments-panel");
    kui_comments_panel::render(state, ui)
}
```

## Interaction

Switch between `Open`, `Resolved`, and `All` threads via the sliding pill bar, sort by recency or runnable `/edit` commands, click `Run edit` on any `/edit` comment or reply to apply and undo AI revisions, toggle resolution per thread, and compose replies or new comments with `@mention` and `/edit` chips.

## API

Primary KUI type: `CommentsPanel` (`kui::components::comments_panel::CommentsPanel`).
Event type: `CommentsPanelEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_loading(true)` skeleton placeholders, `with_empty(true)` empty states, and responsive desktop-to-mobile adaptation.

## Motion

Sliding filter pills (`pro_pill_indicator`), `/edit` execution shimmer (`pro_shimmer_text`), feed view transitions (`pro_view_transition`), and reply banner disclosures (`pro_fold`) respect `Theme::reduced_motion`.

Desktop and web use the same pure-K KUI source.
