// Disclosure / modal / overlay surface open-close state & animated presence primitive.
// Exact 1:1 port of KUI registry/src/primitives/disclosure.rs.

namespace kui;

import engine.motion;

enum SurfaceEvent {
    None,
    Opened,
    Closed,
}

struct DisclosureSurface {
    open: bool = false,
    progress: kui_ui::Slide = kui_ui::Slide {},
}

fn disclosure_new(initial_open: bool = false) -> DisclosureSurface {
    let v = if initial_open { 1.0 } else { 0.0 };
    DisclosureSurface { open: initial_open, progress: kui_ui::slide_new(v) }
}

fn set_open(s: DisclosureSurface&, open: bool, reduced_motion: bool) -> SurfaceEvent {
    if s.open == open { return SurfaceEvent.None; }
    s.open = open;
    s.progress.duration(if open { 1.0 } else { 0.0 }, 0.22, reduced_motion);
    if open { SurfaceEvent.Opened } else { SurfaceEvent.Closed }
}

fn toggle_open(s: DisclosureSurface&, reduced_motion: bool) -> SurfaceEvent {
    s.set_open(!s.open, reduced_motion)
}

fn factor(s: DisclosureSurface&, reduced_motion: bool) -> f32, bool {
    s.progress.value(reduced_motion)
}

fn is_visible(s: DisclosureSurface&, reduced_motion: bool) -> bool {
    let v, _ = s.factor(reduced_motion);
    s.open || v > 0.01
}
