// Tabs — Peer views with a sliding selection highlight and directional panel transitions.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/tabs.rs
// and apps/story/src/family_story/workspace.rs.

namespace kui_tabs;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import engine.text;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct TabPage {
    value: const u8[:],
    label: const u8[:],
    body: const u8[:] = "",
    disabled: bool = false,
}

struct TabChanged {
    value: const u8[:],
}

struct Tabs {
    id_str: const u8[:],
    name: const u8[:],
    selected: i64 = 0,
    previous: i64 = -1,
    reveal_selection: bool = true,
    left: kui_ui::Slide = kui_ui::Slide {},
    width: kui_ui::Slide = kui_ui::Slide {},
    height: kui_ui::Slide = kui_ui::Slide {},
    measured: f32 = 0.0,
    motion: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    scroll_x: f32 = 0.0,
    bar_width: f32 = 0.0,
}

fn tab_page(value: const u8[:], label: const u8[:], body: const u8[:] = "", disabled: bool = false) -> TabPage {
    TabPage { value: value, label: label, body: body, disabled: disabled }
}

fn new(id: const u8[:], name: const u8[:], initial: i64 = 0) -> Tabs {
    Tabs {
        id_str: id,
        name: name,
        selected: initial,
        previous: -1,
        reveal_selection: true,
        left: kui_ui::slide_snappy(0.0),
        width: kui_ui::slide_snappy(88.0),
        height: kui_ui::slide_new(0.0),
        measured: 0.0,
        motion: kui_ui::phase_clock_new(),
        scroll_x: 0.0,
        bar_width: 0.0,
    }
}

fn first_enabled(pages: const TabPage[:]) -> i64 {
    for i in 0..pages.len {
        if !pages[i].disabled { return i; }
    }
    -1
}

fn choose(tabs: Tabs&, pages: const TabPage[:], idx: i64, rm: bool) -> bool {
    if idx < 0 || idx >= pages.len { return false; }
    if tabs.selected == idx || pages[idx].disabled { return false; }
    tabs.previous = tabs.selected;
    tabs.selected = idx;
    tabs.reveal_selection = true;
    tabs.height.reset(tabs.measured);
    tabs.motion.restart(rm);
    true
}

fn navigate(tabs: Tabs&, pages: const TabPage[:], key: const u8[:], rm: bool) -> bool {
    let cur = if tabs.selected >= 0 { tabs.selected } else { 0 };
    var next: i64 = -1;
    if key == "Home" {
        for i in 0..pages.len {
            if !pages[i].disabled { next = i; break; }
        }
    } else if key == "End" {
        var i = pages.len - 1;
        while i >= 0 {
            if !pages[i].disabled { next = i; break; }
            i -= 1;
        }
    } else if key == "Left" {
        var i = cur - 1;
        while i >= 0 {
            if !pages[i].disabled { next = i; break; }
            i -= 1;
        }
        if next < 0 {
            var j = pages.len - 1;
            while j >= 0 {
                if !pages[j].disabled { next = j; break; }
                j -= 1;
            }
        }
    } else {
        for i in (cur + 1)..pages.len {
            if !pages[i].disabled { next = i; break; }
        }
        if next < 0 {
            for i in 0..pages.len {
                if !pages[i].disabled { next = i; break; }
            }
        }
    }
    if next >= 0 {
        return choose(tabs, pages, next, rm);
    }
    false
}

fn render_page_body(ui: kui_ui::Ui&, body: const u8[:]) -> kui_ui::El {
    let p = kui::paint_get();
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(
            kui_ui::text_el(ui, body)
                .text_size(14.0)
                .text_center()
                .text_color(p.secondary)
        )
}

fn render_with_bodies(
    tabs: Tabs&,
    ui: kui_ui::Ui&,
    pages: const TabPage[:],
) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(tabs.id_str);
    let strip_eid = kui_ui::eid_child(base, "tab-strip");
    let left_edge_eid = kui_ui::eid_child(base, "edge-left");
    let right_edge_eid = kui_ui::eid_child(base, "edge-right");
    let motion_eid = kui_ui::eid_child(base, "motion");
    var changed = false;

    if pages.len == 0 {
        return kui_ui::div(ui).id_u64(base), false;
    }
    if tabs.selected < 0 || tabs.selected >= pages.len || pages[tabs.selected].disabled {
        tabs.selected = first_enabled(pages);
        if tabs.selected < 0 {
            return kui_ui::div(ui).id_u64(base), false;
        }
    }

    // Restore animation springs & scroll state from retained state
    {
        let st .= ui.state_of(base);
        if st.initialized {
            tabs.left = st.primary_slide;
            tabs.width = st.secondary_slide;
            tabs.scroll_x = st.scroll_x;
            tabs.previous = st.int_val;
            tabs.motion = st.clock;
            tabs.measured = st.float_val;
        }
    }
    {
        let mst .= ui.state_of(motion_eid);
        if mst.initialized {
            tabs.height = mst.primary_slide;
            tabs.bar_width = mst.float_val;
        }
    }

    // Read observed strip bounds from previous frame
    let strip_bounds = ui.bounds_of(strip_eid);
    if strip_bounds.size.width > 1.0 {
        tabs.bar_width = strip_bounds.size.width;
    }

    // Process tab click & keyboard navigation (Arrow Left/Right, Home/End)
    for i in 0..pages.len {
        let page = pages[i];
        let tid = kui_ui::eid_child(base, page.value);
        if !page.disabled && ui.was_clicked(tid) {
            if choose(tabs, pages, i, rm) {
                changed = true;
            }
            ui.set_focus(tid, false);
        }
        if ui.is_focused(tid) && pages.len > 1 {
            if ui.key_pressed_named("Right") {
                if navigate(tabs, pages, "Right", rm) { changed = true; }
            } else if ui.key_pressed_named("Left") {
                if navigate(tabs, pages, "Left", rm) { changed = true; }
            } else if ui.key_pressed_named("Home") {
                if navigate(tabs, pages, "Home", rm) { changed = true; }
            } else if ui.key_pressed_named("End") {
                if navigate(tabs, pages, "End", rm) { changed = true; }
            }
        }
    }

    let idx = tabs.selected;
    let panel_eid = kui_ui::eid_child(base, str("panel-", idx));
    let observed_h = ui.bounds_of(panel_eid).size.height;
    if observed_h > 1.0 {
        tabs.measured = observed_h;
    }

    // Exact deterministic tab widths matching upstream tabs.rs: (24. + measure(label, 14.)).ceil().max(88.)
    var widths: f32[>..] = [];
    var offset: f32 = 0.0;
    var total_w: f32 = 8.0;
    for i in 0..pages.len {
        let tw = max(88.0, ceil(24.0 + kui_ui::measure_text_width(pages[i].label, 14.0, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Medium)));
        if i < idx {
            offset += tw + 4.0;
        }
        widths.push(tw);
        total_w += tw;
        if i > 0 { total_w += 4.0; }
    }

    // Sample motion clock & sliding highlight springs
    let age, clock_active = tabs.motion.time(0.6, rm);
    let f = kui_ui::ease(min(1.0, age / 0.24));
    if tabs.previous < 0 {
        tabs.left.reset(offset);
        tabs.width.reset(widths[idx]);
    } else {
        tabs.left.duration(offset, 0.28, rm);
        tabs.width.duration(widths[idx], 0.28, rm);
    }
    let ind_left, left_active = tabs.left.value(rm);
    let ind_width, width_active = tabs.width.value(rm);
    var anim_active = clock_active || left_active || width_active;

    // Handle horizontal overflow scroll & edge arrows
    let room = tabs.bar_width;
    let max_scroll = max(0.0, total_w - room);
    if room > 0.0 && total_w > room + 1.0 {
        if ui.was_clicked(left_edge_eid) {
            tabs.scroll_x = kui_ui::clampf(tabs.scroll_x - room * 0.75, 0.0, max_scroll);
        }
        if ui.was_clicked(right_edge_eid) {
            tabs.scroll_x = kui_ui::clampf(tabs.scroll_x + room * 0.75, 0.0, max_scroll);
        }
        if tabs.reveal_selection {
            let active_left = offset + 4.0;
            let right_edge = active_left + widths[idx];
            if active_left < tabs.scroll_x + 30.0 {
                tabs.scroll_x = max(0.0, active_left - 34.0);
            } else if right_edge > tabs.scroll_x + room - 30.0 {
                tabs.scroll_x = min(max_scroll, right_edge + 34.0 - room);
            }
            tabs.reveal_selection = false;
        }
        tabs.scroll_x = kui_ui::clampf(tabs.scroll_x, 0.0, max_scroll);
    } else {
        tabs.scroll_x = 0.0;
        tabs.reveal_selection = false;
    }

    // Build sliding indicator + tab items
    var items = kui_ui::div(ui)
        .relative()
        .left(-tabs.scroll_x)
        .flex_row()
        .items_center()
        .p(4.0)
        .gap(4.0)
        .w(total_w)
        .flex_none()
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(4.0)
                .left(4.0 + ind_left)
                .w(ind_width)
                .h(36.0)
                .rounded(radius)
                .border_1()
                .border_color(p.line)
                .bg(p.panel)
                .shadow_sm()
        );

    for i in 0..pages.len {
        let page = pages[i];
        let is_sel = i == idx;
        let tid = kui_ui::eid_child(base, page.value);
        let hovered = ui.is_hovered(tid);
        let fg = if is_sel || (!page.disabled && hovered) { p.ink } else { p.secondary };

        var tab = kui_ui::div(ui)
            .id_u64(tid)
            .role(kgpui::Role.Tab)
            .aria_label(page.label)
            .selected(is_sel)
            .disabled(page.disabled)
            .relative()
            .flex_none()
            .w(widths[i])
            .h(36.0)
            .flex_row()
            .items_center()
            .justify_center()
            .rounded(radius)
            .child(
                kui_ui::text_el(ui, page.label)
                    .text_size(14.0)
                    .font_medium()
                    .text_color(fg)
                    .whitespace_nowrap()
            );

        if is_sel {
            tab = tab.tab_index(0).focus_ring(p.ink);
        } else {
            tab = tab.tab_index(-1);
        }
        if page.disabled {
            tab = tab.opacity(0.5);
        } else {
            tab = tab.cursor_pointer();
        }
        items = items.child(tab);
    }

    let strip = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "tabs-viewport"))
        .max_w(total_w)
        .w_full()
        .overflow_hidden()
        .child(items);

    var shell = kui_ui::div(ui)
        .id_u64(strip_eid)
        .role(kgpui::Role.TabList)
        .aria_label(tabs.name)
        .relative()
        .max_w(ui.viewport_w - 32.0)
        .rounded(radius)
        .overflow_hidden()
        .border_1()
        .border_color(p.line)
        .bg(p.stage)
        .child(strip);

    // Overflow scroll arrows (matching upstream tabs.rs)
    if room > 0.0 && total_w > room + 1.0 {
        if tabs.scroll_x > 1.0 {
            let lbl_l = kui::tr(ui, "Scroll left", "向左滚动");
            shell = shell.child(
                kui_ui::div(ui)
                    .id_u64(left_edge_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(lbl_l)
                    .tab_index(0)
                    .absolute()
                    .top(0.0)
                    .bottom(0.0)
                    .left(0.0)
                    .w(33.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .bg(p.stage)
                    .cursor_pointer()
                    .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.ink))
            );
        }
        if tabs.scroll_x + room + 1.0 < total_w {
            let lbl_r = kui::tr(ui, "Scroll right", "向右滚动");
            shell = shell.child(
                kui_ui::div(ui)
                    .id_u64(right_edge_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(lbl_r)
                    .tab_index(0)
                    .absolute()
                    .top(0.0)
                    .bottom(0.0)
                    .right(0.0)
                    .w(33.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .bg(p.stage)
                    .cursor_pointer()
                    .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 14.0, p.ink))
            );
        }
    }

    // Directional panel transition (outgoing ghost + incoming slide-fade)
    let direction: f32 = if tabs.previous >= 0 && tabs.previous > idx { -1.0 } else { 1.0 };
    var panel = kui_ui::div(ui)
        .relative()
        .w_full()
        .mt(16.0)
        .flex_col();

    if tabs.measured > 0.0 && age < 0.6 {
        tabs.height.duration(tabs.measured, 0.3, rm);
        let h_val, h_active = tabs.height.value(rm);
        if h_active { anim_active = true; }
        if h_val > 1.0 {
            panel = panel.h(h_val).overflow_hidden();
        }
    }

    if age < 0.1 && tabs.previous >= 0 && tabs.previous < pages.len {
        let leave = kui_ui::ease(age / 0.1);
        panel = panel.child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(-6.0 * direction * leave)
                .w_full()
                .opacity(1.0 - leave)
                .child(render_page_body(ui, pages[tabs.previous].body))
        );
    }

    let live = kui_ui::div(ui)
        .id_u64(panel_eid)
        .role(kgpui::Role.TabPanel)
        .aria_label(pages[idx].label)
        .relative()
        .left(direction * 8.0 * (1.0 - f))
        .w_full()
        .flex_none()
        .opacity(f)
        .child(render_page_body(ui, pages[idx].body));

    panel = panel.child(live);

    // Save retained state
    {
        let st .= ui.state_of(base);
        st.initialized = true;
        st.primary_slide = tabs.left;
        st.secondary_slide = tabs.width;
        st.scroll_x = tabs.scroll_x;
        st.int_val = tabs.previous;
        st.clock = tabs.motion;
        st.float_val = tabs.measured;
    }
    {
        let mst .= ui.state_of(motion_eid);
        mst.initialized = true;
        mst.primary_slide = tabs.height;
        mst.float_val = tabs.bar_width;
    }
    if anim_active {
        ui.request_animation_frame();
    }

    let root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_col()
        .items_center()
        .child(shell)
        .child(panel);
    return root, changed;
}

// Upstream WorkspaceStory ("tabs") exact demo:
// Overview / Activity / Settings with exact bilingual copy in a 420px stage.
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:tabs");
    var sel: i64 = 0;
    {
        let r .= ui.state_of(sid);
        if r.initialized { sel = r.int_val; }
    }

    let pages: TabPage[3] = [
        tab_page(
            "overview",
            kui::tr(ui, "Overview", "概览"),
            kui::tr(ui, "A calm summary of this workspace and its current health.", "查看工作区概况与当前运行状况。"),
        ),
        tab_page(
            "activity",
            kui::tr(ui, "Activity", "动态"),
            kui::tr(ui, "Emma reviewed the latest changes a few minutes ago.", "艾玛几分钟前审阅了最新更改。"),
        ),
        tab_page(
            "settings",
            kui::tr(ui, "Settings", "设置"),
            kui::tr(ui, "Choose who can publish and receive notifications.", "选择谁可以发布或接收通知。"),
        ),
    ];

    var tabs = new("views", kui::tr(ui, "Workspace views", "工作区视图"), sel);
    let view, _ = render_with_bodies(tabs, ui, pages);

    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = tabs.selected;
    }

    let stage_w = min(420.0, max(1.0, ui.viewport_w - 32.0));
    kui_ui::div(ui)
        .w(stage_w).flex_col().items_center().min_w_0().child(view)
}
