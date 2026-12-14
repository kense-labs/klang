# Now playing

Now playing with a host-controlled audio adapter.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add now-playing`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.now_playing;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_now_playing::new("now-playing");
    kui_now_playing::render(state, ui)
}
```

## Interaction

The host provides the device or audio playback adapter.

## API

`set_playing` · `(bool, kui_ui::Ui&)`

Subscribe to requests and provide actual state from the host.

Event: `PlayerEvent`.

## Motion

The visual follows state and respects reduced motion.

Desktop GPU and web use the exact same pure K KUI component.
