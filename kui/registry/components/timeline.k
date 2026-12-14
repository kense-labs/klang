// Chronological entries grouped by day with an inline detail disclosure.
// Direct pure-K port of upstream KUI `registry/src/components/timeline.rs`
// and `apps/story/src/family_story/insights.rs` ("timeline").

namespace kui_timeline;

import std;
import math;
import kgpui;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;

struct TimelineEntry {
    key: i64,
    group: u8[..48],
    title: u8[..160],
    detail: u8[..160],
    time: u8[..32],
}

fn entry(key: i64, group: const u8[:], title: const u8[:], detail: const u8[:], time: const u8[:]) -> TimelineEntry {
    var g: u8[..48] = [];
    g.append(group);
    var t: u8[..160] = [];
    t.append(title);
    var d: u8[..160] = [];
    d.append(detail);
    var tm: u8[..32] = [];
    tm.append(time);
    return TimelineEntry { key: key, group: g, title: t, detail: d, time: tm };
}

struct Timeline {
    id: u8[..64],
    entries: TimelineEntry[..24],
}

fn new(id: const u8[:], entries: TimelineEntry[..24]) -> Timeline {
    var tid: u8[..64] = [];
    tid.append(id);
    return Timeline { id: tid, entries: entries };
}

fn render(tl: const Timeline&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();

    let root_eid = kui_ui::eid_hash(tl.id);
    let item_base = kui_ui::eid_child(root_eid, "item");
    let anim_base = kui_ui::eid_child(root_eid, "anim");

    // Currently disclosed entry key stored in root_eid.int_val (-1 = none)
    var open_key: i64 = -1;
    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = -1;
        }
        open_key = st.int_val;
    }

    for i in 0..tl.entries.len {
        let k = tl.entries[i].key;
        if ui.was_clicked(kui_ui::eid_index(item_base, k)) {
            open_key = if open_key == k { -1 } else { k };
        }
    }

    {
        let st .= ui.state_of(root_eid);
        st.int_val = open_key;
    }

    var list = kui_ui::div(ui)
        .id(tl.id)
        .w_full()
        .max_w(480.0)
        .max_h(320.0)
        .overflow_y_scroll()
        .flex_col()
        .gap(2.0);

    var last_group: u8[..48] = [];
    for i in 0..tl.entries.len {
        let e = tl.entries[i];
        let k = e.key;
        if last_group != e.group {
            last_group = e.group;
            list = list.child(
                kui_ui::div(ui)
                    .py_pad(8.0)
                    .child(
                        kui_ui::text_el(ui, e.group)
                            .text_size(14.0)
                            .font_medium()
                            .text_color(p.ink)
                    )
            );
        }

        let is_open = open_key == k;
        let aeid = kui_ui::eid_index(anim_base, k);
        var det_f: f32 = if is_open { 1.0 } else { 0.0 };
        var mark_f: f32 = 1.0;
        var stem_f: f32 = 1.0;
        {
            let st .= ui.state_of(aeid);
            if !st.initialized {
                st.initialized = true;
                let init_vis: f32 = if k >= 4 && !reduced { 0.0 } else { 1.0 };
                st.primary_slide = kui_ui::slide_new(if is_open { 1.0 } else { 0.0 });
                st.secondary_slide = kui_ui::slide_new(init_vis);
                st.hover_slide = kui_ui::slide_new(init_vis);
                if init_vis < 0.5 {
                    st.secondary_slide.duration(1.0, 0.26, reduced);
                    st.hover_slide.delayed(1.0, 0.4, 0.10, reduced);
                }
            } else {
                let target_d: f32 = if is_open { 1.0 } else { 0.0 };
                if abs(st.primary_slide.to - target_d) > 0.001 {
                    st.primary_slide.duration(target_d, if is_open { 0.4 } else { 0.28 }, reduced);
                }
            }
            let dv, d_act = st.primary_slide.value(reduced);
            let mv, m_act = st.secondary_slide.value(reduced);
            let sv, s_act = st.hover_slide.value(reduced);
            det_f = kui_ui::clamp01(dv);
            mark_f = kui_ui::clamp01(mv);
            stem_f = kui_ui::clamp01(sv);
            if d_act || m_act || s_act { ui.request_animation_frame(); }
        }

        let ieid = kui_ui::eid_index(item_base, k);
        var copy = kui_ui::div(ui)
            .flex_1()
            .min_w(0.0)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .id_u64(ieid)
                    .w_full()
                    .min_h(32.0)
                    .px_pad(8.0)
                    .py_pad(6.0)
                    .rounded(r_surf)
                    .bg(if ui.is_hovered(ieid) { p.hover } else { kui_ui::transparent_black() })
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(
                        kui_ui::text_el(ui, e.title)
                            .text_size(13.0)
                            .text_color(p.ink)
                    )
            );

        if is_open || det_f > 0.01 {
            copy = copy.child(
                kui_ui::div(ui)
                    .pl(12.0)
                    .pb(4.0)
                    .opacity(det_f)
                    .child(
                        kui_ui::text_el(ui, e.detail)
                            .text_size(12.5)
                            .text_color(p.secondary)
                    )
            );
        }

        let dot_sz = 7.0 * (0.4 + 0.6 * mark_f);
        let rail = kui_ui::div(ui)
            .relative()
            .w(12.0)
            .min_h(32.0)
            .flex_none()
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .top(20.0)
                    .bottom(0.0)
                    .left(5.0)
                    .w(1.0)
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .h_pct(stem_f)
                            .bg(p.line)
                    )
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .top(12.0)
                    .left(2.0 + (7.0 - dot_sz) * 0.5)
                    .size(dot_sz)
                    .rounded_full()
                    .bg(p.secondary.opacity(mark_f))
            );

        list = list.child(
            kui_ui::div(ui)
                .w_full()
                .py_pad(2.0)
                .flex_row()
                .items_start()
                .gap(8.0)
                .opacity(mark_f)
                .child(rail)
                .child(copy)
                .child(
                    kui_ui::text_el(ui, e.time)
                        .flex_none()
                        .pt(8.0)
                        .text_size(12.5)
                        .text_color(p.secondary)
                        .whitespace_nowrap()
                )
        );
    }

    return list;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();

    let state_eid = kui_ui::eid_hash("timeline-demo-state");
    let add_eid = kui_ui::eid_hash("timeline-add-update");

    var added_count: i64 = 0;
    {
        let st .= ui.state_of(state_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 0;
        }
        if ui.was_clicked(add_eid) && st.int_val < 16 {
            st.int_val = st.int_val + 1;
        }
        added_count = st.int_val;
    }

    var entries: TimelineEntry[..24] = [];
    // Prepend dynamically added updates (newest first)
    var a_idx = added_count;
    while a_idx >= 1 {
        var title_s: u8[>..] = [];
        format(title_s, kui::tr(ui, "Project update", "项目动态"), " ", a_idx);
        entries.push(entry(
            3 + a_idx,
            kui::tr(ui, "Today", "今天"),
            title_s,
            kui::tr(ui, "Published to the team timeline", "已发布到团队时间线"),
            kui::tr(ui, "Now", "刚刚"),
        ));
        a_idx = a_idx - 1;
    }

    entries.push(entry(
        0,
        kui::tr(ui, "Today", "今天"),
        kui::tr(ui, "Emma merged the checkout redesign", "Emma 合并了结算页改版"),
        "PR #482",
        "11m",
    ));
    entries.push(entry(
        1,
        kui::tr(ui, "Today", "今天"),
        kui::tr(ui, "Staging deploy passed", "预发布部署通过"),
        "Build 1,284",
        "1h",
    ));
    entries.push(entry(
        2,
        kui::tr(ui, "Today", "今天"),
        kui::tr(ui, "Ava commented on billing", "Ava 评论了账单设置"),
        kui::tr(ui, "Design review", "设计审阅"),
        "2h",
    ));
    entries.push(entry(
        3,
        kui::tr(ui, "Friday", "周五"),
        kui::tr(ui, "Release notes updated", "更新发布说明"),
        "v2.8",
        "17:40",
    ));

    let tl = new("timeline-scroll", entries);
    let list_el = render(tl, ui);

    let prim_bg, prim_fg = kui::tone_colors(p, kui::Tone.Primary);
    let add_btn = kui_ui::div(ui)
        .id_u64(add_eid)
        .flex_none()
        .h(34.0)
        .px_pad(12.0)
        .rounded(r_surf)
        .bg(if ui.is_hovered(add_eid) { kui::primary_hover(p, 0.1) } else { prim_bg })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Add update", "添加动态"))
                .text_size(13.0)
                .font_medium()
                .text_color(prim_fg)
                .whitespace_nowrap()
        );

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Checkout redesign", "结算页改版"))
                .text_size(15.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(add_btn);

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(520.0)
                .p(20.0)
                .rounded(r_surf)
                .border_1()
                .border_color(p.line)
                .bg(p.panel)
                .flex_col()
                .gap(16.0)
                .child(header)
                .child(list_el)
        );
}
