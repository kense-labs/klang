// Quota visualization with independently addressable segments.
// Direct pure-K port of upstream KUI `registry/src/components/usage_meter.rs`
// and `apps/story/src/family_story/insights.rs` ("usage-meter").

namespace kui_usage_meter;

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

fn fmt_1dp(v: f32) -> u8[>..] {
    var out: u8[>..] = [];
    var a = v;
    if a < 0.0 {
        out.append("-");
        a = -a;
    }
    let tenths: i64 = (a * 10.0 + 0.5) as i64;
    format(out, tenths / 10, ".", tenths % 10);
    return out;
}

struct Allocation {
    label: u8[..96],
    amount: f32,
    color: kgpui::Hsla,
}

fn allocation(label: const u8[:], amount: f32, color: kgpui::Hsla) -> Allocation {
    var lbl: u8[..96] = [];
    lbl.append(label);
    return Allocation {
        label: lbl,
        amount: max(0.0, amount),
        color: color,
    };
}

struct UsageMeter {
    id: u8[..96],
    label: u8[..128],
    unit: u8[..32],
    capacity: f32,
    parts: Allocation[..12],
}

fn new(id: const u8[:], label: const u8[:], unit: const u8[:], capacity: f32, parts: Allocation[..12]) -> UsageMeter {
    var mid: u8[..96] = [];
    mid.append(id);
    var mlbl: u8[..128] = [];
    mlbl.append(label);
    var mu: u8[..32] = [];
    mu.append(unit);
    return UsageMeter {
        id: mid,
        label: mlbl,
        unit: mu,
        capacity: max(0.0, capacity),
        parts: parts,
    };
}

fn render(m: const UsageMeter&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();

    let root_eid = kui_ui::eid_hash(m.id);

    var selected: i64 = -1;
    var registered = false;
    var cap_shown: f32 = m.capacity;
    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = -1;
            st.primary_slide = kui_ui::slide_new(m.capacity);
            st.bool_val = false;
        }
        selected = st.int_val;
        registered = st.bool_val;
    }

    for i in 0..m.parts.len {
        let ceid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "alloc"), i);
        if ui.was_clicked(ceid) {
            selected = if selected == i { -1 } else { i };
        }
    }
    let free_eid = kui_ui::eid_child(root_eid, "available-quota");
    if ui.was_clicked(free_eid) {
        let free_idx = m.parts.len;
        selected = if selected == free_idx { -1 } else { free_idx };
    }

    {
        let st .= ui.state_of(root_eid);
        st.int_val = selected;
        st.bool_val = true;
        if abs(st.primary_slide.to - m.capacity) > 0.001 {
            st.primary_slide.duration(m.capacity, 0.4, reduced);
        }
        let cv, c_act = st.primary_slide.value(reduced);
        cap_shown = cv;
        if c_act { ui.request_animation_frame(); }
    }

    var shown: f32[>..] = [];
    var sum: f32 = 0.0;
    for i in 0..m.parts.len {
        let seid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "seg-slide"), i);
        var val: f32 = m.parts[i].amount;
        {
            let st .= ui.state_of(seid);
            if !st.initialized {
                st.initialized = true;
                st.primary_slide = kui_ui::slide_new(0.0);
                if registered {
                    st.primary_slide.duration(m.parts[i].amount, 0.4, reduced);
                } else {
                    st.primary_slide.delayed(m.parts[i].amount, 0.58, i * 0.07, reduced);
                }
            } else if abs(st.primary_slide.to - m.parts[i].amount) > 0.001 {
                st.primary_slide.duration(m.parts[i].amount, 0.4, reduced);
            }
            let sv, s_act = st.primary_slide.value(reduced);
            val = max(0.0, sv);
            if s_act { ui.request_animation_frame(); }
        }
        shown.push(val);
        sum = sum + val;
    }

    let total = max(max(sum, cap_shown), 0.0001);
    let free = cap_shown - sum;

    var free_caption: u8[>..] = [];
    format(
        free_caption,
        fmt_1dp(abs(free)),
        " ",
        m.unit,
        " ",
        if free >= 0.0 { kui::tr(ui, "free", "可用") } else { kui::tr(ui, "over quota", "超出配额") },
    );

    var summary_caption: u8[>..] = [];
    format(summary_caption, fmt_1dp(sum), " / ", fmt_1dp(cap_shown), " ", m.unit);

    var meter_bar = kui_ui::div(ui)
        .id(m.id)
        .w_full()
        .h(14.0)
        .rounded(r_surf)
        .bg(p.line)
        .overflow_hidden()
        .flex_row();

    for i in 0..m.parts.len {
        let frac = kui_ui::clamp01(shown[i] / total);
        let seg_op: f32 = if selected < 0 || selected == i { 1.0 } else { 0.45 };
        meter_bar = meter_bar.child(
            kui_ui::div(ui)
                .h_full()
                .w_pct(frac)
                .bg(m.parts[i].color)
                .opacity(seg_op)
        );
    }

    var legend = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0);

    for i in 0..m.parts.len {
        let ceid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "alloc"), i);
        var chip_txt: u8[>..] = [];
        format(chip_txt, m.parts[i].label, "  ", fmt_1dp(shown[i]));
        let chip_bg = if selected == i || ui.is_hovered(ceid) { p.hover } else { kui_ui::transparent_black() };
        legend = legend.child(
            kui_ui::div(ui)
                .id_u64(ceid)
                .flex_none()
                .h(28.0)
                .px_pad(8.0)
                .rounded(r_surf)
                .bg(chip_bg)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::div(ui).flex_none().size(7.0).rounded_full().bg(m.parts[i].color))
                .child(
                    kui_ui::text_el(ui, chip_txt)
                        .text_size(12.0)
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        );
    }

    if free > 0.0 {
        var free_txt: u8[>..] = [];
        format(free_txt, kui::tr(ui, "Free", "可用"), "  ", fmt_1dp(free));
        let f_bg = if selected == m.parts.len || ui.is_hovered(free_eid) { p.hover } else { kui_ui::transparent_black() };
        legend = legend.child(
            kui_ui::div(ui)
                .id_u64(free_eid)
                .flex_none()
                .h(28.0)
                .px_pad(8.0)
                .rounded(r_surf)
                .bg(f_bg)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, free_txt)
                        .text_size(12.0)
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        );
    }

    return kui_ui::div(ui)
        .w_full()
        .max_w(496.0)
        .p(20.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, m.label)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                )
                .child(
                    kui_ui::text_el(ui, free_caption)
                        .flex_none()
                        .text_size(13.0)
                        .text_color(p.secondary)
                        .whitespace_nowrap()
                )
        )
        .child(
            kui_ui::text_el(ui, summary_caption)
                .text_size(22.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(meter_bar)
        .child(legend);
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let state_eid = kui_ui::eid_hash("usage-meter-demo-state");

    var add_gb: f32 = 0.0;
    var cap_gb: f32 = 15.0;
    {
        let st .= ui.state_of(state_eid);
        if !st.initialized {
            st.initialized = true;
            st.float_val = 0.0;
            st.float_val2 = 15.0;
        }
        add_gb = st.float_val;
        cap_gb = st.float_val2;
    }

    let b0_id = "usage-demo-add";
    let b1_id = "usage-demo-reset";
    let b2_id = "usage-demo-cap15";
    let b3_id = "usage-demo-cap50";
    let b0_eid = kui_ui::eid_hash(b0_id);
    let b1_eid = kui_ui::eid_hash(b1_id);
    let b2_eid = kui_ui::eid_hash(b2_id);
    let b3_eid = kui_ui::eid_hash(b3_id);

    if ui.was_clicked(b0_eid) { add_gb = add_gb + 1.2; }
    if ui.was_clicked(b1_eid) { add_gb = 0.0; }
    if ui.was_clicked(b2_eid) { cap_gb = 15.0; }
    if ui.was_clicked(b3_eid) { cap_gb = 50.0; }

    {
        let st .= ui.state_of(state_eid);
        st.float_val = add_gb;
        st.float_val2 = cap_gb;
    }

    var parts: Allocation[..12] = [];
    parts.push(allocation(kui::tr(ui, "Documents", "文档"), 4.2 + add_gb, kui_ui::rgb(0x454545)));
    parts.push(allocation(kui::tr(ui, "Photos", "照片"), 5.1, kui_ui::rgb(0x848484)));
    parts.push(allocation(kui::tr(ui, "Backups", "备份"), 3.1, kui_ui::rgb(0xacacac)));

    let meter = new("usage_meter-meter", kui::tr(ui, "Storage", "存储空间"), "GB", cap_gb, parts);
    let card = render(meter, ui);

    let prim_bg, prim_fg = kui::tone_colors(p, kui::Tone.Primary);
    let add_bg = if ui.is_hovered(b0_eid) { kui::primary_hover(p, 0.1) } else { prim_bg };
    let add_btn = kui_ui::div(ui)
        .id(b0_id)
        .flex_none()
        .h(34.0)
        .px_pad(12.0)
        .rounded(r_surf)
        .bg(add_bg)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Add files", "添加文件"))
                .text_size(13.0)
                .font_medium()
                .text_color(prim_fg)
                .whitespace_nowrap()
        );

    let reset_btn = kui_ui::div(ui)
        .id(b1_id)
        .flex_none()
        .h(34.0)
        .px_pad(12.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(if ui.is_hovered(b1_eid) { p.hover } else { p.panel })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置"))
                .text_size(13.0)
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    let cap15_btn = kui_ui::div(ui)
        .id(b2_id)
        .flex_none()
        .h(34.0)
        .px_pad(12.0)
        .rounded(r_surf)
        .border_1()
        .border_color(if cap_gb < 20.0 { p.ink } else { p.line })
        .bg(if ui.is_hovered(b2_eid) { p.hover } else { p.panel })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, "15 GB")
                .text_size(13.0)
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    let cap50_btn = kui_ui::div(ui)
        .id(b3_id)
        .flex_none()
        .h(34.0)
        .px_pad(12.0)
        .rounded(r_surf)
        .border_1()
        .border_color(if cap_gb >= 20.0 { p.ink } else { p.line })
        .bg(if ui.is_hovered(b3_eid) { p.hover } else { p.panel })
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, "50 GB")
                .text_size(13.0)
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    let toolbar = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .justify_center()
        .gap(6.0)
        .child(add_btn)
        .child(reset_btn)
        .child(cap15_btn)
        .child(cap50_btn);

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .gap(12.0)
        .child(card)
        .child(toolbar);
}
