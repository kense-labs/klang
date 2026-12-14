# Reply draft

Generate and edit a reply before inserting it into a host composer.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add reply-draft`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.reply_draft;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_reply_draft::new("reply-draft");
    kui_reply_draft::render(state, ui)
}
```

## Interaction

Choose a quick reply, tone or length. Stop or retry generation, edit the draft, then insert it. A result arriving during editing requires a choice.

## API

Use `with_sender_image(image)` to set the source portrait and `with_model(name)` to identify the host-selected model.

`append` · `(u64, &str, kui_ui::Ui&) -> bool`

Handle Requested and Cancelled in the host; pass the request ID to append, finish or fail. Insert reports the edited text; the host controls insertion and sending.

Event: `ReplyDraftEvent`.

## Motion

Status fades in, while incoming text is displayed in a separate preview. Reduced motion shows the final state immediately.

Desktop GPU and web use the exact same pure K KUI component.
