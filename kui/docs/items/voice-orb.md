# Voice orb

Voice orb with a host-controlled audio adapter.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add voice-orb`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.voice_orb;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_voice_orb::new("voice-orb");
    kui_voice_orb::render(state, ui)
}
```

## Interaction

The host provides the device or audio playback adapter.

## API

`set_state` · `(VoiceState, kui_ui::Ui&)`

Subscribe to requests and provide actual state from the host.

Event: `VoiceOrbEvent`.

## Motion

The visual follows state and respects reduced motion.

Desktop GPU and web use the exact same pure K KUI component.
