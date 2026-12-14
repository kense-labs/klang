# Voice session

Monitor and control a live bidirectional voice call with an agent—dual scrolling audio waveforms (`You` and `Agent`) with the turn-taking silence pause measured in milliseconds between them, spoken words firming up live, and a stacked `Endpoint` + `STT` + `LLM` + `TTS` + `Network` latency breakdown plotted against a target budget line.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add voice-session`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.voice_session;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_voice_session::new("voice-session");
    kui_voice_session::render(state, ui)
}
```

## Interaction

Hover or click the millisecond pause pill between the two waveform tracks to inspect the turn-taking silence gap. Hover or focus any stage in the latency legend (`Endpoint`, `STT`, `LLM`, `TTS`, `Network`) to spotlight its slice in the stacked budget bar. Click `Barge in` to interrupt the agent mid-sentence and switch immediately to `Listening`, `Pause` / `Resume` to freeze or resume the live stream, or open the top-right `Call settings` menu to toggle the transcript or switch between `600 ms` and `800 ms` latency budgets.

## API

Primary KUI type: `VoiceSession` (`kui::components::voice_session::VoiceSession`).
Event type: `VoiceSessionEvent`.

Supports light/dark `Theme` modes, bilingual `UiLanguage`, loading skeletons, empty states, and narrow-width layout below `400px`.

## Motion

Every `90ms` new waveform bars scroll smoothly across both `PathBuilder` tracks while spoken words firm up from faint to ink and latency numbers roll via `pro_rolling_number`; `Theme::reduced_motion` steps cleanly without continuous shimmer or glide.

Desktop and web use the same pure-K KUI source.
