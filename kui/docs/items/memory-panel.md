# Memory panel

Grouped and editable assistant memory manager with a master `Use memory` capsule switch, `pro_pill_indicator` category filter chips, inline search, per-row `Editor` rename, `Pause`, and `Forget` actions, `+ New memory` composer, and a timed bottom `Undo` tray.

## Install

```k
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
```

Initialize KUI with `kui::init(cx)` before opening a window. To copy this item into your project, run `kui init` and `kui add memory-panel`; replace `kui::` imports below with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.memory_panel;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_memory_panel::new("memory-panel");
    kui_memory_panel::render(state, ui)
}
```

## Interaction

Flip `Use memory` in the top-right to disable personalization without deleting stored facts. Switch between `All`, `Preferences`, `Work`, `Projects`, and `People` filter chips or click the magnifier to search inline. Hover or focus any memory row to Edit its text inline (`Enter` or `⌘↵` to save, `Esc` to cancel), Pause/Resume it, or Forget it—forgetting reveals an `Undo` button in the bottom tray that restores the memory to its original slot.

## API

Primary KUI type: `MemoryPanel` (`kui::components::memory_panel::MemoryPanel`).
Event type: `MemoryPanelEvent`.

Supports light and dark `Theme` modes, bilingual `UiLanguage` (`English` / `Chinese`), `with_title(...)`, `with_enabled(...)`, `with_memories(...)`, `with_categories(...)`, `with_max_height(...)`, `with_undo_seconds(...)`, `with_loading(true)`, and `with_empty(true)`.

## Motion

Category filter selection glides across chips via `pro_pill_indicator`; flipping `Use memory` off unfolds an informational banner via `pro_fold`; header and footer counts micro-roll via `pro_rolling_number`; and forgetting a row animates the `Undo` tray via `pro_presence`. Respects `Theme::reduced_motion` and adapts chip counts below `340px`.

Desktop and web use the same pure-K KUI source.
