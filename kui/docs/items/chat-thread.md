# ChatThread

Read a conversation and append a new message in sequence.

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
kui add chat-thread
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.chat_thread;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_chat_thread::new("chat-thread");
    kui_chat_thread::render(state, ui)
}
```

## Interaction

Group adjacent messages by author. Sending requires a nonempty draft and online presence.

## API

`new` · `(id, topic, Vec<Message>, window, cx)`

Message supplies author, time, body, ownership, an optional attachment and count. Handle Send, Attach, Download and React in the host.

Event: `ChatEvent`.

## Motion

Counts crossfade their old and new values over 100/160ms. New messages enter from 4px and follow the bottom only if the reader is already there.

Desktop GPU and web use the exact same pure K KUI component.
