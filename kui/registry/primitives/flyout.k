// Flyout anchor positioning & viewport collision flipping for popovers, menus, and tooltips.
// Exact 1:1 port of KUI registry/src/primitives/flyout.rs.

namespace kui;

import std;
import engine.geom;

enum FlyoutSide {
    Bottom,
    Top,
    Right,
    Left,
}

enum FlyoutAlign {
    Start,
    Center,
    End,
}

fn place_flyout(
    anchor: kui_ui::Bounds,
    content_w: f32,
    content_h: f32,
    viewport_w: f32,
    viewport_h: f32,
    side: FlyoutSide = FlyoutSide.Bottom,
    align: FlyoutAlign = FlyoutAlign.Start,
    offset: f32 = 6.0,
    margin: f32 = 8.0,
) -> kgpui::Point {
    var x = anchor.origin.x;
    var y = anchor.bottom() + offset;

    match side {
        Bottom => {
            y = anchor.bottom() + offset;
            if y + content_h > viewport_h - margin && anchor.origin.y - offset - content_h >= margin {
                y = anchor.origin.y - offset - content_h;
            }
        },
        Top => {
            y = anchor.origin.y - offset - content_h;
            if y < margin && anchor.bottom() + offset + content_h <= viewport_h - margin {
                y = anchor.bottom() + offset;
            }
        },
        Right => {
            x = anchor.right() + offset;
            y = anchor.origin.y;
            if x + content_w > viewport_w - margin && anchor.origin.x - offset - content_w >= margin {
                x = anchor.origin.x - offset - content_w;
            }
        },
        Left => {
            x = anchor.origin.x - offset - content_w;
            y = anchor.origin.y;
            if x < margin && anchor.right() + offset + content_w <= viewport_w - margin {
                x = anchor.right() + offset;
            }
        },
    }

    if side == FlyoutSide.Bottom || side == FlyoutSide.Top {
        match align {
            Start => { x = anchor.origin.x; },
            Center => { x = anchor.origin.x + (anchor.size.width - content_w) * 0.5; },
            End => { x = anchor.right() - content_w; },
        }
    }

    x = min(max(margin, x), max(margin, viewport_w - margin - content_w));
    y = min(max(margin, y), max(margin, viewport_h - margin - content_h));
    kui_ui::point(x, y)
}
