# Dictation button

Request dictation and insert a recognized draft.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add dictation-button`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.dictation_button;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_dictation_button::new("dictation-button");
    kui_dictation_button::render(state, ui)
}
```

## Interaction

The host owns microphone permission, recognition and editor insertion. A changed insertion point requires confirmation.

## API

`set_transcript` · `(impl const u8[:], impl const u8[:], kui_ui::Ui&)`

Capture session_id on Start or Retry and use set_phase_for, set_transcript_for, set_level_for and finish_recognition_for. Confirm Insert then set Idle with the same ID. Old unscoped methods are compatible but require host-side stale-callback filtering.

Event: `DictationEvent`.

## Motion

The control grows into a compact listening row; reduced motion updates immediately.

Desktop GPU and web use the exact same pure K KUI component.
