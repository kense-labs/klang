# ExplanationNote

Disclose a reasoning summary beside the response it explains.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Library examples use `kui::` imports. Call `kui::init_theme()` before rendering the first frame.
See the [platform guide](https://github.com/kense-labs/KUI/blob/main/docs/PLATFORMS.md)
for features and host setup. Use `kui.engine.gpu` for native Metal/Vulkan/D3D12 or `kui.engine.wasm_bridge` for WebAssembly.

To own this component's source instead:

```bash
kui init
kui add reasoning-block
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.reasoning_block;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_reasoning_block::new("reasoning-block");
    kui_reasoning_block::render(state, ui)
}
```

## Interaction

While streaming, the preview shows the newest two lines. Natural completion opens the full transcript for reading or copying. You can fold it again. Stop preserves the text received so far, and Retry starts a fresh stream. The live demo waits while the finished transcript is open.

## API

`set_state` · `(NoteState, cx)`

Pass progress headings and paragraphs as notes, or supply cumulative plain text to set_transcript. NoteState supports Live, Finished, Stopped and Interrupted. Supply elapsed seconds and an optional error. plain() embeds the view in a message, and set_expanded controls its disclosure. Subscribe to StopRequested to cancel the producer and RetryRequested to restart it.

Event: `StopRequested, RetryRequested`.

## Motion

The 44px header uses the light- or dark-surface Kense mark and stays in place. New chunks fade for 140ms. Wrapped preview lines glide upward on a 240ms spring. After two lines, the top 16px of the 40px preview fades the outgoing text into the surface. Measured disclosure height follows a reversible 260ms spring. Labels crossfade over 100/160ms, and the live label shimmers while seconds roll. Reduced motion renders the settled positions and omits shimmer and chunk fades.

Desktop GPU and web use the exact same pure K KUI component.
