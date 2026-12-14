# SkeletonMorph

A KUI loading region that transitions measured placeholders into ready content.

```sh
kui add skeleton-morph
```

```k
import std;
import kgpui from "./kui/vendor/kgpui";
import kui from "./kui/registry";
import engine.element;
import components.skeleton_morph;

fn view(ui: kui_ui::Ui&) -> kui_ui::El {
    var state = kui_skeleton_morph::new("skeleton-morph");
    kui_skeleton_morph::render(state, ui)
}
```

For copied source, use `components.skeleton_morph`. The host sets the state with `set_loading`. Build the layout in reading order and give each block a unique, stable ID within its region.

| Region option | K type | Default |
| --- | --- | --- |
| Loading | `bool` | Required |
| Layout | `Fn(&mut MorphLayout<'_>) -> kui_ui::El` | Required |
| `with_stagger` | `f32` | 0.04 seconds |
| `with_loading_label` | `const u8[:]` | Loading, localized |
| `with_role` | `Role` | Group |
| `with_style` | `Fn(Div) -> Div` | No custom style |
| `with_visibility` | `Fn(&App) -> bool` | Window visibility |

| Block option | K type | Default |
| --- | --- | --- |
| Ready content | `FnOnce(kui_ui::Ui&) -> kui_ui::El` | Required at `layout.block` |
| `with_width` | `Into<DefiniteLength>` | 100% |
| `with_height` | `Into<DefiniteLength>` | 12px, or the text line boxes |
| `with_radius` | `MorphRadius` | Theme radius. Use `Circle` for an avatar |
| `with_lines` | `usize` | Unset. Multiple lines shorten the last bar |
| `with_line_height` | `Pixels` | 20px |
| `with_role` | `Role` | Unset |
| `with_style` | `Fn(Div) -> Div` | No custom style |

Loading shapes paint without mounting the ready content. Each reveal uses the measured starting box and the ready bounds, and the region clips to its eased height. Use explicit line heights and similar placeholder widths for predictable reflow. Reloading immediately restores the skeleton. Reduced motion removes stretching and pulsing and uses a short fade. The loading label is exposed through a status node, and the ready content retains its KUI semantics.
