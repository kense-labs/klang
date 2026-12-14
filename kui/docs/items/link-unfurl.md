# Link unfurl

Compose a message and show a host-resolved link preview before sending.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add link-unfurl`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.link_unfurl;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_link_unfurl::new("link-unfurl");
    kui_link_unfurl::render(state, ui)
}
```

## Interaction

The component does not visit URLs. It emits Resolve, Cancel, Open and Send for the host to handle. Responses must match the request ID. A send failure preserves the draft; edits made while sending are not cleared by an older success.

## API

`resolve_preview` · `(u64, Result<Option<LinkPreview>, const u8[:]>, kui_ui::Ui&)`

set_text updates the composer; resolve_preview returns a host-supplied preview or error; resolve_send confirms or fails sending. Images, when supplied, must be decoded RenderImage values. Removing a link or replacing it emits Cancel for its outstanding preview.

`with_samples` accepts a list of `LinkSample` values with labels, example drafts and icons. Selecting one replaces the draft. Use `with_collapsed_previews` to let the reader open a resolved card from its link.

Event: `LinkUnfurlEvent`.

## Motion

The card expands and collapses with a reduced-motion-aware transition; hidden previews do not request animation frames. Inline link morph, multiple link previews, Alt+Enter, drag-to-collapse, live announcements and real visual/accessibility acceptance remain pending.

Desktop GPU and web use the exact same pure K KUI component.
