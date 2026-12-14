// Breadcrumb — An ancestor trail with animated presence and an operable overflow segment.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/breadcrumb.rs
// and apps/story/src/family_story/navigation.rs.

namespace kui_breadcrumb;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.nav;

struct Navigated {
    index: i64,
}

struct Breadcrumb {
    id_str: const u8[:],
    current: i64 = 0,
    mounted: bool = false,
    limit: i64 = 9999,
    more: bool = false,
}

fn new(id: const u8[:], count: i64) -> Breadcrumb {
    Breadcrumb {
        id_str: id,
        current: max(0, count - 1),
        mounted: false,
        limit: 9999,
        more: false,
    }
}

fn with_limit(b: Breadcrumb, n: i64) -> Breadcrumb {
    var out = b;
    out.limit = max(2, n);
    out
}

fn navigate_to(b: Breadcrumb&, ui: kui_ui::Ui&, total: i64, target_idx: i64) -> bool {
    if target_idx < 0 || target_idx >= total { return false; }
    let base = kui_ui::eid_hash(b.id_str);
    let rm = kui::disabled_motion();
    for i in 0..total {
        let pid = kui_ui::eid_child(base, str("pres-", i));
        let target: f32 = if i <= target_idx { 1.0 } else { 0.0 };
        let dur: f32 = if i <= target_idx { 0.20 } else { 0.10 };
        {
            let st .= ui.state_of(pid);
            if b.mounted {
                if !st.initialized {
                    st.initialized = true;
                    st.primary_slide.reset(if i <= b.current { 1.0 } else { 0.0 });
                }
                st.primary_slide.duration(target, dur, rm);
            } else {
                st.initialized = true;
                st.primary_slide.reset(target);
            }
        }
    }
    b.current = target_idx;
    b.more = false;
    true
}

fn crumb_button(
    ui: kui_ui::Ui&,
    eid: u64,
    name: const u8[:],
    is_current: bool,
) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let fg = if is_current { p.ink } else { p.secondary };
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(name)
        .tab_index(0)
        .h(28.0)
        .px_pad(6.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(r)
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, name)
                .text_size(13.0)
                .font_medium()
                .text_color(fg)
                .whitespace_nowrap()
        )
}

fn render(
    b: Breadcrumb&,
    ui: kui_ui::Ui&,
    segments: const u8[:][:],
) -> kui_ui::El, i64 {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(b.id_str);
    let more_eid = kui_ui::eid_child(base, "more");
    var navigated: i64 = -1;

    if segments.len == 0 {
        return kui_ui::div(ui).id_u64(base), -1;
    }
    if b.current < 0 { b.current = 0; }
    if b.current >= segments.len { b.current = segments.len - 1; }

    // Ensure every segment's presence slide is initialized on first mount
    for i in 0..segments.len {
        let pid = kui_ui::eid_child(base, str("pres-", i));
        let st .= ui.state_of(pid);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide.reset(if i <= b.current { 1.0 } else { 0.0 });
        }
    }
    b.mounted = true;

    // Check clicks on overflow trigger & crumb items
    if ui.was_clicked(more_eid) {
        b.more = !b.more;
    }
    for i in 0..segments.len {
        let cid = kui_ui::eid_child(base, str("crumb-", i));
        let mcid = kui_ui::eid_child(base, str("mcrumb-", i));
        if ui.was_clicked(cid) || ui.was_clicked(mcid) {
            if navigate_to(b, ui, segments.len, i) {
                navigated = i;
            }
        }
    }

    // Sample all presence slides
    var alphas: f32[>..] = [];
    var anim_active = false;
    for i in 0..segments.len {
        let pid = kui_ui::eid_child(base, str("pres-", i));
        var a: f32 = if i <= b.current { 1.0 } else { 0.0 };
        var act = false;
        {
            let st .= ui.state_of(pid);
            let v, active = st.primary_slide.value(rm);
            a = kui_ui::clamp01(v);
            act = active;
        }
        alphas.push(a);
        if act { anim_active = true; }
    }
    if anim_active { ui.request_animation_frame(); }

    let n = b.current + 1;
    let eff_limit = if ui.viewport_w < 480.0 { min(b.limit, 3) } else { b.limit };
    let hidden = max(0, n - eff_limit);

    var trail = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(3.0);

    var menu = kui_ui::div(ui)
        .flex_col()
        .gap(4.0);

    for i in 0..segments.len {
        let a = alphas[i];
        if i >= n && a < 0.001 {
            continue;
        }
        if i > 0 && i <= hidden {
            let mcid = kui_ui::eid_child(base, str("mcrumb-", i));
            menu = menu.child(crumb_button(ui, mcid, segments[i], i == b.current));
            if i != 1 {
                continue;
            }
            let show_path_lbl = kui::tr(ui, "Show path", "显示路径");
            let more_btn = kui_ui::div(ui)
                .id_u64(more_eid)
                .role(kgpui::Role.Button)
                .aria_label(show_path_lbl)
                .expanded(b.more)
                .tab_index(0)
                .h(28.0)
                .px_pad(8.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .rounded(r)
                .bg(if b.more { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, "…").text_size(14.0).font_medium().text_color(p.secondary));
            trail = trail.child(more_btn);
        } else {
            let cid = kui_ui::eid_child(base, str("crumb-", i));
            var cb = crumb_button(ui, cid, segments[i], i == b.current)
                .relative()
                .left(-8.0 * (1.0 - a))
                .opacity(a);
            if i >= n {
                cb = cb.tab_index(-1);
            }
            trail = trail.child(cb);
        }

        if i + 1 < segments.len && alphas[i + 1] > 0.001 {
            trail = trail.child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .opacity(alphas[i + 1])
                    .child(kui::glyph_icon(ui, kui::Glyph.Slash, 12.0, p.faint))
            );
        }
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Navigation)
        .aria_label(kui::tr(ui, "Breadcrumb", "面包屑导航"))
        .max_w(ui.viewport_w - 32.0)
        .flex_col()
        .items_start()
        .gap(6.0)
        .child(trail);

    if b.more && hidden > 0 {
        let drop = kui::nav_panel(ui)
            .p(4.0)
            .gap(2.0)
            .shadow_sm()
            .child(menu);
        root = root.child(drop);
    }

    return root, navigated;
}

// Upstream NavDemo ("breadcrumb") exact story:
// Trail starting at Projects / Launch / Design review with drill-down path rows below.
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:breadcrumb");

    var current: i64 = 2;
    var more_open = false;
    var mounted = false;
    {
        let st .= ui.state_of(sid);
        if st.initialized {
            current = st.int_val;
            more_open = st.bool_val;
            mounted = true;
        }
    }

    let segments: const u8[:][5] = [
        kui::tr(ui, "Projects", "项目"),
        kui::tr(ui, "Launch", "发布"),
        kui::tr(ui, "Design review", "设计评审"),
        kui::tr(ui, "Motion pass", "动效检查"),
        kui::tr(ui, "Final copy", "最终文案"),
    ];

    var bc = Breadcrumb {
        id_str: "breadcrumb-demo",
        current: current,
        mounted: mounted,
        limit: 4,
        more: more_open,
    };

    // Handle drill-down path buttons below the breadcrumb trail
    let path_base = kui_ui::eid_hash("demo:breadcrumb:path");
    var drill_idx: i64 = -1;
    var k = current + 1;
    while k < 5 && k <= current + 2 {
        let peid = kui_ui::eid_child(path_base, str("p-", k));
        if ui.was_clicked(peid) {
            drill_idx = k;
        }
        k += 1;
    }
    if drill_idx >= 0 {
        let _ = navigate_to(bc, ui, 5, drill_idx);
    }

    let trail_el, _ = render(bc, ui, segments);

    {
        let st .= ui.state_of(sid);
        st.initialized = true;
        st.int_val = bc.current;
        st.bool_val = bc.more;
    }

    let panel_w = min(480.0, max(280.0, ui.viewport_w - 32.0));
    var shell = kui::nav_panel(ui)
        .w(panel_w)
        .p(12.0)
        .gap(8.0)
        .child(trail_el);

    var j = bc.current + 1;
    while j < 5 && j <= bc.current + 2 {
        let peid = kui_ui::eid_child(path_base, str("p-", j));
        let name = segments[j];
        let row_btn = kui_ui::div(ui)
            .id_u64(peid)
            .role(kgpui::Role.Button)
            .aria_label(name)
            .tab_index(0)
            .w_full()
            .h(34.0)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .justify_between()
            .rounded(r)
            .bg(p.stage)
            .hover_bg(p.hover)
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui_ui::text_el(ui, name).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(kui_ui::text_el(ui, "›").text_size(14.0).text_color(p.secondary));
        shell = shell.child(row_btn);
        j += 1;
    }

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(shell)
}
