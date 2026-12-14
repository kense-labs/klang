# WorkspacePicker

Find and activate a team without leaving the current workspace.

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
kui add team-switcher
```

For copied source, replace `kui::` imports with `ui::`.

## Usage

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.team_switcher;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_team_switcher::new("team-switcher");
    kui_team_switcher::render(state, ui)
}
```

## Interaction

The list starts with a search row whose underline gains contrast on focus. Use the arrows or Cmd/Ctrl+1–9 to choose a workspace. Create and Join have separate inputs. Escape returns to the list, clears a filter, then closes and restores trigger focus.

The list shows up to six 48px rows, with a shorter viewport in small windows. Longer lists scroll below the fixed search field and above the fixed actions. The highlighted row stays visible during keyboard navigation. With an empty query, Home and End jump to the ends of the menu. In the embedded preview, the next outward wheel event or new outward swipe at the boundary scrolls the page. A swipe that starts within the list stays there until release.

## API

`new` · `(id, Vec<Workspace>, window, cx)`

Workspace includes ID, plan, member count and role. Handle switch, create and join events separately.

Event: `WorkspaceEvent`.

## Motion

List, Create and Join share a panel up to 360px wide. The panel, form fields and row highlights share an 8px corner radius. On an internal route change the incoming content fades in over 160ms and travels 6px in the navigation direction. Reduced motion omits the travel. Closing retains outgoing rows, and switching workspaces crossfades the trigger name.

Desktop GPU and web use the exact same pure K KUI component.
