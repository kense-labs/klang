# CommentThread

Read, reply to and resolve a discussion in context.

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
kui add comment-thread
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.comment_thread;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_comment_thread::new("comment-thread");
    kui_comment_thread::render(state, ui)
}
```

## Interaction

Use stable message keys for replies, edits and removals. Resolving closes the composer.

## API

`new` · `(id, subject, Vec<Comment>, window, cx)`

Comment uses a stable key and optional parent key. Apply CommentEvent mutations to the host-owned conversation.

Event: `CommentEvent`.

## Motion

Each reply retains its content during exit and clips to its measured height. Rapid changes reverse from the displayed height and velocity.

Desktop GPU and web use the exact same pure K KUI component.
