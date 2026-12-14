# Agent loop

Follow an agent through context gathering, tool calls, and verification.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this component into your project, run `kui init` and `kui add agent-loop`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.agent_loop;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_agent_loop::new("agent-loop");
    kui_agent_loop::render(state, ui)
}
```

## Interaction

Use Play/Pause, Next step or Restart to control the sample run. Tab to the controls and use the arrow keys to choose a playback speed. The host supplies the timeline; the component does not call an agent or tools.

## API

`set_playing` · `(bool, kui_ui::Ui&)`

Use set_playing, step, restart and set_speed. Autoplay is off by default; autoplay(true) starts the first visible run. Set visibility in an embedded host to pause when the preview leaves the viewport. Events report station changes and completion.

Event: `AgentLoopEvent`. The K `restart` method returns to Ready; the preview’s Restart button immediately starts a new run. Next step pauses after the next context or result arrives. At narrow widths the last result occupies one shared slot; wider layouts retain the latest tool and check separately.

## Motion

The active point travels clockwise and pauses in place. Tools and checks resolve in fixed slots. Off-screen playback pauses. Reduced motion removes the moving trail and reveals each step without travel.

Desktop GPU and web use the exact same pure K KUI component.
