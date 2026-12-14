# Signature pad

Draw and edit a signature, then export its strokes as SVG.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add signature-pad`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.signature_pad;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_signature_pad::new("signature-pad");
    kui_signature_pad::render(state, ui)
}
```

## Interaction

Draw with a mouse or touch; undo, redo, replay, export PNG or clear. With the canvas focused, use Cmd/Ctrl+Z, Shift+Cmd/Ctrl+Z and Delete. The demo shows export status; the host supplies file saving.

## API

`to_svg` · `(u32, u32) -> String`

strokes returns normalized points and pressure. to_svg and to_png produce SVG text and PNG bytes; saving the bytes is the host’s responsibility. KUI mouse and touch input uses neutral pressure; host pen adapters can provide real pressure with begin_sample and append_sample.

Event: `SignatureChanged / SignaturePngExported`.

## Motion

Ink follows input as pressure-scaled strokes. Replay reveals samples in order; reduced motion shows the complete signature immediately.

Desktop GPU and web use the exact same pure K KUI component.
