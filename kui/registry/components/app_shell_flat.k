// Edge-to-edge application shell split by single hairlines.
// Exact pure-K source-to-source port of KUI registry/src/components/app_shell_flat.rs.
// Shares navigation, command search, and tabbed work-area behavior of AppShell while laying
// the sidebar, continuous 48px header bar, main canvas, and work area flat across the window.

namespace kui;

import engine.state;
import engine.element;
import .app_shell;

// Edge-to-edge variant of AppShell with a continuous header bar and hairline dividers.
struct AppShellFlat {
    inner: AppShell,
}

fn app_shell_flat_new(id_str: const u8[:] = "app-shell-flat") -> AppShellFlat {
    AppShellFlat {
        inner: app_shell_new(id_str, AppShellLayout.Flat),
    }
}

fn app_shell_flat_with_preset(flat_sh: AppShellFlat, preset: AppShellPreset) -> AppShellFlat {
    var out = flat_sh;
    app_shell_apply_preset(out.inner, preset);
    out.inner.layout = AppShellLayout.Flat;
    out
}

fn app_shell_flat_with_workspace(flat_sh: AppShellFlat, workspace: const u8[:]) -> AppShellFlat {
    var out = flat_sh;
    out.inner = app_shell_with_workspace(out.inner, workspace);
    out.inner.layout = AppShellLayout.Flat;
    out
}

fn app_shell_flat_shell(flat_sh: AppShellFlat&) -> AppShell& {
    return flat_sh.inner;
}

fn app_shell_flat_render(flat_sh: AppShellFlat&, ui: kui_ui::Ui&) -> kui_ui::El {
    flat_sh.inner.layout = AppShellLayout.Flat;
    app_shell_render(flat_sh.inner, ui)
}

fn app_shell_flat_demo(ui: kui_ui::Ui&) -> kui_ui::El {
    app_shell_demo(ui, true)
}

// Preserved public helper used by flat Pro screens.
fn render_app_shell_flat(
    ui: kui_ui::Ui&,
    shell_id: const u8[:],
    workspace: const u8[:],
    nav_items: const ShellNavItem[:],
    active_idx: i64&,
    sidebar_open: bool&,
    content: kui_ui::El,
) -> kui_ui::El, i64 {
    render_app_shell(ui, shell_id, workspace, nav_items, active_idx, sidebar_open, content, true)
}
