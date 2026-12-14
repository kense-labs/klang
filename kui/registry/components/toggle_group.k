// ToggleGroup — A compact single- or multiple-selection toggle group with gliding or joining fills.
// Source-to-source pure-K port of KUI registry/src/components/toggle_group.rs & extra_story/inputs.rs.

namespace kui_toggle_group;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import engine.text;
import foundation.tokens;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum ToggleMode {
    Single,
    Multiple,
}

struct ToggleOption {
    key: const u8[:],
    label: const u8[:],
    icon: kui::Glyph = kui::Glyph.Check,
    has_icon: bool = false,
    icon_only: bool = false,
    disabled: bool = false,
}

struct ToggleGroup {
    id_str: const u8[:],
    label_str: const u8[:],
    mode: ToggleMode = ToggleMode.Single,
    selected_mask: u64 = 1,
    is_disabled: bool = false,
}

fn new(
    id: const u8[:],
    label: const u8[:] = "Alignment",
    mode: ToggleMode = ToggleMode.Single,
    selected_mask: u64 = 1,
) -> ToggleGroup {
    ToggleGroup {
        id_str: id,
        label_str: label,
        mode: mode,
        selected_mask: selected_mask,
        is_disabled: false,
    }
}

fn with_disabled(tg: ToggleGroup, d: bool) -> ToggleGroup {
    ToggleGroup { is_disabled: d, ..tg }
}

fn is_selected_idx(tg: const ToggleGroup&, i: i64) -> bool {
    let bit: u64 = 1 << ((i % 63) as u64);
    (tg.selected_mask & bit) != 0
}

fn render(tg: ToggleGroup&, ui: kui_ui::Ui&, items: const ToggleOption[:]) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let r = kui::surface_radius();
    let item_r = max(4.0, r - 3.0);
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(tg.id_str);
    var changed = false;

    for i in 0..items.len {
        let opt = items[i];
        let cid = kui_ui::eid_child(base, opt.key);
        if !tg.is_disabled && !opt.disabled && ui.was_clicked(cid) {
            let bit: u64 = 1 << ((i % 63) as u64);
            if tg.mode == ToggleMode.Single {
                if tg.selected_mask != bit {
                    tg.selected_mask = bit;
                    changed = true;
                }
            } else {
                tg.selected_mask ^= bit;
                changed = true;
            }
        }
    }

    let fill_color = p.panel.blend(p.ink.opacity(if dark { 0.14 } else { 0.11 }));

    var widths: f32[>..] = [];
    var sel_idx: i64 = -1;
    var target_x: f32 = 3.0;
    var target_w: f32 = 36.0;
    var cur_x: f32 = 3.0;
    for i in 0..items.len {
        let opt = items[i];
        let show_text = !(opt.icon_only && opt.has_icon);
        var w: f32 = 36.0;
        if show_text {
            let tw = ceil(kui_ui::measure_text_width(opt.label, 14.0, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Medium));
            w = max(36.0, tw + 22.0 + (if opt.has_icon { 22.0 } else { 0.0 }));
        }
        widths.push(w);
        if tg.mode == ToggleMode.Single && tg.is_selected_idx(i) && sel_idx < 0 {
            sel_idx = i;
            target_x = cur_x;
            target_w = w;
        }
        cur_x += w + 2.0;
    }

    var bar = kui_ui::div(ui)
        .id_u64(base)
        .role(if tg.mode == ToggleMode.Single { kgpui::Role.RadioGroup } else { kgpui::Role.Group })
        .aria_label(tg.label_str)
        .relative().flex_none()
        .p(3.0).rounded(r).border_1().border_color(p.line).bg(p.panel)
        .flex_row().items_center().gap(2.0);

    if tg.mode == ToggleMode.Single && sel_idx >= 0 {
        var hx: f32 = target_x;
        var hw: f32 = target_w;
        {
            let st .= ui.state_of(base);
            if !st.initialized {
                st.initialized = true;
                st.primary_slide.reset(target_x);
                st.secondary_slide.reset(target_w);
            }
            st.primary_slide.duration(target_x, 0.42, rm);
            st.secondary_slide.duration(target_w, 0.42, rm);
            let xv, xa = st.primary_slide.value(rm);
            let wv, wa = st.secondary_slide.value(rm);
            hx = xv;
            hw = max(24.0, wv);
            if xa || wa { ui.request_animation_frame(); }
        }
        bar = bar.child(
            kui_ui::div(ui)
                .absolute().left(hx).top(3.0).w(hw).h(36.0)
                .rounded(item_r).bg(fill_color)
        );
    }

    for i in 0..items.len {
        let opt = items[i];
        let cid = kui_ui::eid_child(base, opt.key);
        let active = tg.is_selected_idx(i);
        let prev_active = i > 0 && tg.is_selected_idx(i - 1);
        let next_active = i + 1 < items.len && tg.is_selected_idx(i + 1);
        let off = tg.is_disabled || opt.disabled;
        let show_text = !(opt.icon_only && opt.has_icon);

        var fill_t: f32 = if active { 1.0 } else { 0.0 };
        {
            let cst .= ui.state_of(cid);
            if !cst.initialized {
                cst.initialized = true;
                cst.primary_slide.reset(fill_t);
            }
            cst.primary_slide.duration(if active { 1.0 } else { 0.0 }, 0.16, rm);
            let fv, fa = cst.primary_slide.value(rm);
            fill_t = kui_ui::clamp01(fv);
            if fa { ui.request_animation_frame(); }
        }

        let ink = if active { p.ink } else { p.secondary };
        var cell = kui_ui::div(ui)
            .id_u64(cid)
            .role(if tg.mode == ToggleMode.Single { kgpui::Role.RadioButton } else { kgpui::Role.Button })
            .aria_label(opt.label)
            .checked(active)
            .disabled(off)
            .tab_index(if off { -1 } else { 0 })
            .flex_none().w(widths[i]).h(36.0)
            .rounded(item_r)
            .flex_row().items_center().justify_center().gap(6.0)
            .focus_ring(p.focus);

        if tg.mode == ToggleMode.Multiple {
            cell = cell.bg(fill_color.opacity(fill_t));
            if active && prev_active {
                cell = cell.rounded_tl(0.0).rounded_bl(0.0).ml(-2.0);
            }
            if active && next_active {
                cell = cell.rounded_tr(0.0).rounded_br(0.0);
            }
        } else {
            cell = cell.bg(kgpui::transparent_black());
        }

        if off {
            cell = cell.opacity(0.45).cursor_not_allowed();
        } else {
            cell = cell.cursor_pointer();
            if !active { cell = cell.hover_bg(p.tray); }
        }

        if opt.has_icon {
            cell = cell.child(kui::glyph_icon(ui, opt.icon, 16.0, ink));
        }
        if show_text {
            cell = cell.child(
                kui_ui::text_el(ui, opt.label).text_size(14.0).font_medium().text_color(ink).whitespace_nowrap()
            );
        }
        bar = bar.child(cell);
    }

    if tg.is_disabled { bar = bar.opacity(0.52); }
    return bar, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let s_align = kui_ui::eid_hash("demo:toggle-group:align");
    let s_fmt = kui_ui::eid_hash("demo:toggle-group:fmt");

    var align_mask: u64 = 1;
    var fmt_mask: u64 = 1; // Bold active initially
    {
        let sa .= ui.state_of(s_align);
        if !sa.initialized { sa.initialized = true; sa.int_val = 1; }
        align_mask = sa.int_val as u64;
    }
    {
        let sf .= ui.state_of(s_fmt);
        if !sf.initialized { sf.initialized = true; sf.int_val = 1; }
        fmt_mask = sf.int_val as u64;
    }

    let align_opts: ToggleOption[3] = [
        ToggleOption { key: "left", label: kui::tr(ui, "Left", "左对齐") },
        ToggleOption { key: "center", label: kui::tr(ui, "Center", "居中") },
        ToggleOption { key: "right", label: kui::tr(ui, "Right", "右对齐") },
    ];
    let fmt_opts: ToggleOption[3] = [
        ToggleOption { key: "bold", label: kui::tr(ui, "Bold", "粗体") },
        ToggleOption { key: "italic", label: kui::tr(ui, "Italic", "斜体") },
        ToggleOption { key: "underline", label: kui::tr(ui, "Underline", "下划线") },
    ];

    var tg_a = new("tg-align", kui::tr(ui, "Alignment", "对齐方式"), ToggleMode.Single, align_mask);
    let el_a, _ = tg_a.render(ui, align_opts);

    var tg_f = new("tg-fmt", kui::tr(ui, "Formatting", "格式"), ToggleMode.Multiple, fmt_mask);
    let el_f, _ = tg_f.render(ui, fmt_opts);

    {
        let sa2 .= ui.state_of(s_align);
        sa2.int_val = tg_a.selected_mask as i64;
    }
    {
        let sf2 .= ui.state_of(s_fmt);
        sf2.int_val = tg_f.selected_mask as i64;
    }

    let is_bold = (tg_f.selected_mask & 1) != 0;
    let is_italic = (tg_f.selected_mask & 2) != 0;
    let is_underline = (tg_f.selected_mask & 4) != 0;

    let sample = kui::tr(
        ui,
        "Our spring release is about the details people touch every day: faster search, calmer notifications, and a sidebar that remembers where you left off.",
        "春季版本聚焦每个人每天都会触碰的细节：更快的搜索、更安静的通知，以及会记住上次停留在哪里的侧边栏。",
    );

    var para = kui_ui::text_el(ui, sample)
        .text_size(15.0).line_height(24.0)
        .text_color(if is_italic { p.secondary } else { p.ink });
    if is_bold { para = para.font_semibold(); }
    if (tg_a.selected_mask & 2) != 0 { para = para.text_center(); }
    else if (tg_a.selected_mask & 4) != 0 { para = para.text_right(); }

    var para_wrap = kui_ui::div(ui).w_full().child(para);
    if is_underline {
        para_wrap = para_wrap.pb(4.0).border_b_1().border_color(p.ink.opacity(0.35));
    }

    kui_ui::div(ui)
        .w_full().max_w(510.0)
        .rounded(r).border_1().border_color(p.line).bg(p.panel).overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full().px_pad(14.0).py_pad(12.0)
                .border_b_1().border_color(p.line)
                .bg(p.panel.blend(p.stage.opacity(0.35)))
                .flex_row().flex_wrap().items_center().justify_between().gap(8.0)
                .child(el_a)
                .child(el_f)
        )
        .child(
            kui_ui::div(ui)
                .w_full().p(20.0).flex_col().gap(10.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Release note · Paragraph", "发布说明 · 正文段落")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, "15 px / 24 px").text_size(12.0).font_mono().text_color(p.faint).whitespace_nowrap())
                )
                .child(para_wrap)
        )
}
