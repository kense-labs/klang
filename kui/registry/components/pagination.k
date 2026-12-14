// Pagination — Five-slot bounded page navigation where marker and rolling page labels move independently.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/pagination.rs
// and apps/story/src/family_story/navigation.rs.

namespace kui_pagination;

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

struct PageChanged {
    page: i64,
}

struct Pagination {
    id_str: const u8[:],
    count: i64 = 1,
    page: i64 = 1,
    first: i64 = 1,
    belt: kui_ui::Slide = kui_ui::Slide {},
    marker: kui_ui::Slide = kui_ui::Slide {},
}

fn first_for(page: i64, count: i64) -> i64 {
    let hi = max(1, count - 4);
    let raw = max(1, page - 2);
    if raw > hi { hi } else { raw }
}

fn numbers_end(first: i64, count: i64) -> i64 {
    min(first + 4, count)
}

fn slots(page: i64, first: i64) -> f32 {
    (page - first) as f32
}

fn new(id: const u8[:], count_in: i64, page_in: i64) -> Pagination {
    let count = max(1, count_in);
    let page = max(1, min(count, page_in));
    let first = first_for(page, count);
    Pagination {
        id_str: id,
        count: count,
        page: page,
        first: first,
        belt: kui_ui::slide_new(0.0),
        marker: kui_ui::slide_new((page - first) as f32),
    }
}

fn select_page(pg: Pagination&, ui: kui_ui::Ui&, next_in: i64) -> bool {
    let page = max(1, min(pg.count, next_in));
    if page == pg.page { return false; }
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(pg.id_str);
    let first = first_for(page, pg.count);
    let old_first = pg.first;

    if first != old_first {
        let delta = slots(first, old_first);
        let end_new = numbers_end(first, pg.count);
        let end_old = numbers_end(old_first, pg.count);

        // Rebase every label together so rapid reversals never alter neighbor spacing
        pg.belt.translate(kui_ui::clampf(delta, -5.0, 5.0));
        pg.belt.duration(0.0, 0.4, rm);

        // Fade out pages leaving the visible 5-slot window
        var p_old = old_first;
        while p_old <= end_old {
            if p_old < first || p_old > end_new {
                let oid = kui_ui::eid_child(base, str("op-", p_old));
                let ost .= ui.state_of(oid);
                if abs(delta) > 5.0 {
                    ost.primary_slide.reset(0.0);
                } else {
                    if !ost.initialized {
                        ost.initialized = true;
                        ost.primary_slide.reset(1.0);
                    }
                    ost.primary_slide.duration(0.0, 0.09, rm);
                }
            }
            p_old += 1;
        }
        // Fade in pages entering the visible 5-slot window
        var p_new = first;
        while p_new <= end_new {
            let oid = kui_ui::eid_child(base, str("op-", p_new));
            let ost .= ui.state_of(oid);
            if !ost.initialized {
                ost.initialized = true;
                ost.primary_slide.reset(0.0);
            }
            ost.primary_slide.duration(1.0, 0.2, rm);
            p_new += 1;
        }
    }

    pg.first = first;
    pg.page = page;
    pg.marker.duration(slots(page, first), 0.32, rm);
    true
}

fn render(pg: Pagination&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let theme = kui::theme_global();
    let accent = theme.accent.for_mode(theme.mode);
    let selected_bg = p.panel.blend(accent.opacity(0.16));
    let selected_ink = theme.accent.visible_ink(p.ink.blend(accent), selected_bg, 4.5);
    let radius = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(pg.id_str);
    let prev_eid = kui_ui::eid_child(base, "prev");
    let next_eid = kui_ui::eid_child(base, "next");
    var changed = false;

    // Restore retained belt & marker slides
    {
        let st .= ui.state_of(base);
        if st.initialized {
            pg.belt = st.primary_slide;
            pg.marker = st.secondary_slide;
            pg.first = max(1, st.int_val);
        } else {
            pg.belt.reset(0.0);
            pg.marker.reset(slots(pg.page, pg.first));
        }
    }

    // Ensure currently visible page opacities are initialized to 1.0 on first mount
    let cur_end = numbers_end(pg.first, pg.count);
    var init_n = pg.first;
    while init_n <= cur_end {
        let oid = kui_ui::eid_child(base, str("op-", init_n));
        let ost .= ui.state_of(oid);
        if !ost.initialized {
            ost.initialized = true;
            ost.primary_slide.reset(1.0);
        }
        init_n += 1;
    }

    // Handle Prev / Next / Page button clicks BEFORE sampling springs
    if pg.page > 1 && ui.was_clicked(prev_eid) {
        if select_page(pg, ui, pg.page - 1) { changed = true; }
    }
    if pg.page < pg.count && ui.was_clicked(next_eid) {
        if select_page(pg, ui, pg.page + 1) { changed = true; }
    }
    let click_lo = max(1, pg.first - 2);
    let click_hi = min(pg.count, pg.first + 6);
    var cn = click_lo;
    while cn <= click_hi {
        let peid = kui_ui::eid_child(base, str("page-", cn));
        if ui.was_clicked(peid) {
            if select_page(pg, ui, cn) { changed = true; }
        }
        cn += 1;
    }

    // Compute exact bounded 5-slot geometry matching upstream pagination.rs
    let visible = min(pg.count, 5);
    let gap_px: f32 = 4.0;
    let fit_w = min(276.0, max(120.0, ui.viewport_w - 32.0));
    let side = kui_ui::clampf((fit_w - gap_px * ((visible + 1) as f32)) / ((visible + 2) as f32), 1.0, 36.0);
    let step = side + gap_px;
    let width = step * (visible as f32) - gap_px;

    let marker_val, marker_active = pg.marker.value(rm);
    let offset, belt_active = pg.belt.value(rm);
    var anim_active = marker_active || belt_active;

    var body = kui_ui::div(ui)
        .relative()
        .w(width)
        .h(36.0)
        .flex_none()
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(step * marker_val)
                .w(side)
                .h(36.0)
                .rounded(radius)
                .border_1()
                .border_color(p.line.blend(accent.opacity(0.65)))
                .bg(selected_bg)
        );

    let first = pg.first;
    let range_end = numbers_end(first, pg.count);
    let scan_lo = max(1, first - 5);
    let scan_hi = min(pg.count, range_end + 5);
    let page_word = kui::tr(ui, "Page", "页码");

    var n = scan_lo;
    while n <= scan_hi {
        let in_range = n >= first && n <= range_end;
        let oid = kui_ui::eid_child(base, str("op-", n));
        var a: f32 = if in_range { 1.0 } else { 0.0 };
        var a_act = false;
        {
            let ost .= ui.state_of(oid);
            if ost.initialized {
                let av, active = ost.primary_slide.value(rm);
                a = kui_ui::clamp01(av);
                a_act = active;
            }
        }
        if a_act { anim_active = true; }

        if in_range || (!rm && a > 0.001) {
            let at = (slots(n, first) + offset) * step;
            let name = str(n);
            if in_range {
                let peid = kui_ui::eid_child(base, str("page-", n));
                let is_sel = pg.page == n;
                let fg = if is_sel { selected_ink } else { p.ink };
                var btn = kui_ui::div(ui)
                    .id_u64(peid)
                    .role(kgpui::Role.Button)
                    .aria_label(str(page_word, " ", n))
                    .selected(is_sel)
                    .tab_index(0)
                    .absolute()
                    .top(0.0)
                    .left(at)
                    .w(side)
                    .h(36.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .rounded(radius)
                    .opacity(a)
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(kui_ui::text_el(ui, name).text_size(13.0).font_medium().text_color(fg).whitespace_nowrap());
                if !is_sel {
                    btn = btn.hover_bg(p.hover);
                }
                body = body.child(btn);
            } else {
                body = body.child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(0.0)
                        .left(at)
                        .w(side)
                        .h(36.0)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .opacity(a)
                        .child(kui_ui::text_el(ui, name).text_size(13.0).text_color(p.ink).whitespace_nowrap())
                );
            }
        }
        n += 1;
    }

    // Save retained state
    {
        let st .= ui.state_of(base);
        st.initialized = true;
        st.primary_slide = pg.belt;
        st.secondary_slide = pg.marker;
        st.int_val = pg.first;
    }
    if anim_active { ui.request_animation_frame(); }

    let prev_dis = pg.page <= 1;
    var prev_btn = kui_ui::div(ui)
        .id_u64(prev_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Previous page", "上一页"))
        .disabled(prev_dis)
        .tab_index(if prev_dis { -1 } else { 0 })
        .w(side)
        .h(36.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(radius)
        .focus_ring(p.focus)
        .child(kui::glyph_icon(ui, kui::Glyph.Undo, 14.0, p.secondary));
    if prev_dis {
        prev_btn = prev_btn.opacity(0.35);
    } else {
        prev_btn = prev_btn.hover_bg(p.hover).cursor_pointer();
    }

    let next_dis = pg.page >= pg.count;
    var next_btn = kui_ui::div(ui)
        .id_u64(next_eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Next page", "下一页"))
        .disabled(next_dis)
        .tab_index(if next_dis { -1 } else { 0 })
        .w(side)
        .h(36.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(radius)
        .focus_ring(p.focus)
        .child(kui::glyph_icon(ui, kui::Glyph.Arrow, 14.0, p.secondary));
    if next_dis {
        next_btn = next_btn.opacity(0.35);
    } else {
        next_btn = next_btn.hover_bg(p.hover).cursor_pointer();
    }

    let root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Navigation)
        .aria_label(kui::tr(ui, "Pagination", "分页"))
        .flex_row()
        .items_center()
        .gap(gap_px)
        .child(prev_btn)
        .child(body)
        .child(next_btn);

    return root, changed;
}

// Upstream NavDemo ("pagination") exact story:
// 24 pages starting on page 2 with "Showing projects 11–20" / "显示项目 11–20".
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let sid = kui_ui::eid_hash("demo:pagination");
    var page: i64 = 2;
    {
        let r .= ui.state_of(sid);
        if r.initialized { page = max(1, min(24, r.int_val)); }
    }

    var pg = new("pagination-demo", 24, page);
    let view, _ = render(pg, ui);

    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = pg.page;
    }

    let lo = (pg.page - 1) * 10 + 1;
    let hi = pg.page * 10;
    let summary = str(kui::tr(ui, "Showing projects", "显示项目"), " ", lo, "–", hi);

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(12.0)
        .p(16.0)
        .child(kui_ui::text_el(ui, summary).text_size(12.0).text_color(p.secondary))
        .child(view)
}
