# StretchRefresh

A scrollable KUI feed that refreshes after a pull from the top or an explicit refresh action.

```sh
kui add stretch-refresh
```

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.stretch_refresh;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_stretch_refresh::new("stretch-refresh");
    kui_stretch_refresh::render(state, ui)
}
```

Place the view in a sized parent. For copied source, use `components.stretch_refresh`.

| Input | K type | Default |
| --- | --- | --- |
| Title | `const u8[:]` | Required |
| Items | `Vec<T>` | Required |
| Key | `Fn(&T) -> const u8[:]` | Required, stable for each row |
| Row renderer | `Fn(&T, kui_ui::Ui&) -> kui_ui::El` | Required |
| Refresh | `Fn(kui_ui::Ui&) -> Task<StretchRefreshResult>` | Required |
| `with_subtitle` | `const u8[:]` | Empty |
| `with_threshold` | `Pixels` | 72px after resistance |
| `with_done_label` | `const u8[:]` | Up to date |
| `with_error_label` | `const u8[:]` | Couldn’t refresh |
| `with_refresh_label` | `const u8[:]` | Refresh |
| `with_style` | `Fn(Div) -> Div` | Theme defaults |

Use `set_items` and `set_subtitle` before resolving the refresh task to update the view. Return `Ok(Some(label))` for a custom result, `Ok(None)` for the default or `Err(StretchRefreshError)` for the configured failure text. Calls to `refresh` while a task is active are coalesced. Existing keys retain identity. Duplicate keys keep their first item.

Mouse and touch pulls arm only at the top edge. A below-threshold or cancelled pull returns to rest. Use a second upward scroll gesture when the feed is already at its top. Enter and Space activate the refresh button. The focused list scrolls with arrows, Page Up, Page Down, Home and End. Reduce Motion keeps the list stationary and shows the same busy and result states.

Use `with_id` to distinguish multiple mounted feeds. Use `with_visibility` to suppress paint requests while a host hides a mounted feed.
