// One-time global KUI theme initialization before opening application windows.
// Exact 1:1 port of KUI registry/src/foundation/init.rs & mod.rs.

namespace kui;

import engine.state;
import .tokens;
import .theme;

// Install KUI foundation globals. Call once before opening windows.
fn init() {
    if g_theme_initialized { return; }
    g_theme = theme_default();
    g_theme_initialized = true;
}

fn init(ui: kui_ui::Ui&) {
    init();
    sync_theme_to_ui(ui);
}

fn reset_theme() {
    g_theme = theme_default();
    g_theme_initialized = true;
}

// Radius shared by control chrome, panels, highlights, and focus outlines (8px default).
fn surface_radius() -> f32 {
    if !g_theme_initialized { return SURFACE_RADIUS; }
    g_theme.tokens.radius.md
}
