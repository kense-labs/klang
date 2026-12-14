# Voice recorder

Voice recorder with a host-controlled audio adapter.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add voice-recorder`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.voice_recorder;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_voice_recorder::new("voice-recorder");
    kui_voice_recorder::render(state, ui)
}
```

## Interaction

The host provides the device or audio playback adapter.

## API

`with_contact(portrait, subtitle)` adds a conversation header and shows the portrait on incoming messages whose author matches the recorder label.

`set_phase` · `(RecorderPhase, kui_ui::Ui&)`

On Start, Stop, Send or Retry capture request_id; use set_phase_for, set_error_for and append_message_for with that ID. Capture session_id for set_audio_for and set_recording_error_for. Message IDs deduplicate confirmations. Legacy unscoped methods remain available but the host must filter stale callbacks itself.

Event: `RecorderEvent`.

## Motion

The visual follows state and respects reduced motion.

Desktop GPU and web use the exact same pure K KUI component.
