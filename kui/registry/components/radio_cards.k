// RadioCards — Descriptive radio cards with responsive grid/list layout and animated selection outline.
// Source-to-source pure-K port of KUI registry/src/components/radio_cards.rs & extra_story/selection_demos.rs.

namespace kui_radio_cards;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.color_motion;
import primitives.family;
import primitives.glyph;

enum RadioCardLayout {
    Grid,
    List,
}

struct RadioCardOption {
    key: const u8[:],
    label: const u8[:],
    detail: const u8[:] = "",
    price: const u8[:] = "",
    icon: kui::Glyph = kui::Glyph.Check,
    has_icon: bool = false,
    disabled: bool = false,
    disabled_reason: const u8[:] = "",
}

struct RadioCardChanged {
    key: const u8[:],
    index: i64,
}

struct RadioCards {
    id_str: const u8[:],
    label_str: const u8[:],
    layout: RadioCardLayout = RadioCardLayout.Grid,
    selected: i64 = 0,
    is_disabled: bool = false,
    min_column_width: f32 = 200.0,
}

fn new(
    id: const u8[:],
    label: const u8[:],
    layout: RadioCardLayout = RadioCardLayout.Grid,
    selected: i64 = 0,
) -> RadioCards {
    RadioCards {
        id_str: id,
        label_str: label,
        layout: layout,
        selected: selected,
        is_disabled: false,
        min_column_width: 200.0,
    }
}

fn with_layout(rc: RadioCards, layout: RadioCardLayout) -> RadioCards {
    RadioCards { layout: layout, ..rc }
}

fn with_min_column_width(rc: RadioCards, w: f32) -> RadioCards {
    RadioCards { min_column_width: w, ..rc }
}

fn render(rc: RadioCards&, ui: kui_ui::Ui&, items: const RadioCardOption[:]) -> kui_ui::El, bool {
    let t = kui::theme_global();
    let colors = t.tokens.colors;
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(rc.id_str);
    var changed = false;

    for i in 0..items.len {
        let item = items[i];
        let cid = kui_ui::eid_child(base, item.key);
        if !rc.is_disabled && !item.disabled && ui.was_clicked(cid) && rc.selected != i {
            rc.selected = i;
            changed = true;
        }
    }

    let is_list = rc.layout == RadioCardLayout.List;
    let is_narrow = ui.viewport_w < 540.0;
    let cols: i64 = if is_list { 1 } else if is_narrow { 1 } else { 2 };

    var container = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.RadioGroup)
        .aria_label(rc.label_str)
        .w_full()
        .flex_col()
        .gap(if is_list { 8.0 } else { 10.0 });

    var i: i64 = 0;
    while i < items.len {
        var row = kui_ui::div(ui).w_full().flex_row().items_stretch().gap(10.0);
        var c: i64 = 0;
        while c < cols && i < items.len {
            let item = items[i];
            let cid = kui_ui::eid_child(base, item.key);
            let sel = rc.selected == i;
            let off = rc.is_disabled || item.disabled;
            let hovered = !off && ui.is_hovered(cid);

            var dot_t: f32 = if sel { 1.0 } else { 0.0 };
            {
                let st .= ui.state_of(cid);
                if !st.initialized {
                    st.initialized = true;
                    st.primary_slide.reset(dot_t);
                }
                st.primary_slide.duration(if sel { 1.0 } else { 0.0 }, 0.26, rm);
                let dv, da = st.primary_slide.value(rm);
                dot_t = kui_ui::clamp01(dv);
                if da { ui.request_animation_frame(); }
            }

            let detail_txt: const u8[:] = if off && item.disabled_reason.len > 0 {
                item.disabled_reason
            } else {
                item.detail
            };

            let bg_c = if off {
                colors.surface_muted
            } else if sel {
                kui::oklab_mix(colors.surface, colors.accent, 0.04)
            } else if hovered {
                kui::oklab_mix(colors.surface, colors.surface_muted, 0.55)
            } else {
                colors.surface
            };
            let bc = if off {
                colors.border
            } else if sel {
                colors.accent
            } else if hovered {
                colors.border_strong
            } else {
                colors.border
            };

            var radio_dot = kui_ui::div(ui)
                .flex_none().size(18.0).rounded_full()
                .border_1().border_color(if sel { colors.accent } else if off { colors.border } else { colors.border_strong })
                .bg(if sel { colors.accent } else { colors.surface })
                .flex_row().items_center().justify_center();
            if dot_t > 0.05 {
                radio_dot = radio_dot.child(
                    kui_ui::div(ui).size(6.5 * dot_t).rounded_full().bg(colors.accent_foreground.opacity(dot_t))
                );
            }

            let title_col = if off { colors.text_muted } else { colors.foreground };
            let detail_col = if off { colors.text_muted } else { colors.text_secondary };

            var card = kui_ui::div(ui)
                .id_u64(cid)
                .role(kgpui::Role.RadioButton)
                .aria_label(item.label)
                .checked(sel)
                .disabled(off)
                .tab_index(if off { -1 } else { 0 })
                .flex_1().min_w(0.0)
                .px_pad(14.0).py_pad(12.0)
                .rounded(r)
                .bg(bg_c)
                .border(if sel { 2.0 } else { 1.0 }).border_color(bc)
                .focus_ring(colors.focus_outline);
            if off { card = card.opacity(0.68).cursor_not_allowed(); }
            else { card = card.cursor_pointer(); }

            if is_list {
                var body = kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, item.label).text_size(14.0).font_medium().text_color(title_col));
                if detail_txt.len > 0 {
                    body = body.child(kui_ui::text_el(ui, detail_txt).text_size(12.5).text_color(detail_col));
                }
                card = card.flex_row().items_center().justify_between().gap(12.0)
                    .child(kui_ui::div(ui).flex_none().child(radio_dot))
                    .child(body);
                if item.price.len > 0 {
                    card = card.child(
                        kui_ui::text_el(ui, item.price).text_size(14.0).font_medium().text_color(title_col).whitespace_nowrap()
                    );
                }
            } else {
                var head = kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(kui_ui::text_el(ui, item.label).text_size(14.0).font_medium().text_color(title_col))
                    .child(radio_dot);
                var body_col = kui_ui::div(ui).w_full().flex_col().gap(4.0).child(head);
                if detail_txt.len > 0 {
                    body_col = body_col.child(kui_ui::text_el(ui, detail_txt).text_size(12.5).text_color(detail_col));
                }
                if item.price.len > 0 {
                    body_col = body_col.child(
                        kui_ui::div(ui).pt(6.0)
                            .child(kui_ui::text_el(ui, item.price).text_size(14.5).font_semibold().text_color(title_col).whitespace_nowrap())
                    );
                }
                card = card.flex_col().child(body_col);
            }

            row = row.child(card);
            i += 1;
            c += 1;
        }
        container = container.child(row);
    }

    return container, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let colors = kui::theme_global().tokens.colors;
    let s_plan = kui_ui::eid_hash("demo:radio-cards:plan");
    let s_del = kui_ui::eid_hash("demo:radio-cards:delivery");

    var plan_sel: i64 = 1; // "two"
    var del_sel: i64 = 0;  // "standard"
    {
        let sp .= ui.state_of(s_plan);
        if !sp.initialized { sp.initialized = true; sp.int_val = 1; }
        plan_sel = sp.int_val;
    }
    {
        let sd .= ui.state_of(s_del);
        if !sd.initialized { sd.initialized = true; sd.int_val = 0; }
        del_sel = sd.int_val;
    }

    let plan_items: RadioCardOption[4] = [
        RadioCardOption {
            key: "one",
            label: kui::tr(ui, "One bag", "一袋"),
            detail: kui::tr(ui, "12 oz, whole bean", "12 盎司，整豆"),
            price: "$18",
        },
        RadioCardOption {
            key: "two",
            label: kui::tr(ui, "Two bags", "两袋"),
            detail: kui::tr(ui, "Two origins each month", "每月两种产地"),
            price: "$34",
        },
        RadioCardOption {
            key: "bulk",
            label: kui::tr(ui, "Bulk", "大包装"),
            detail: kui::tr(ui, "5 lb for the office", "办公室用 5 磅装"),
            price: "$72",
        },
        RadioCardOption {
            key: "decaf",
            label: kui::tr(ui, "Decaf", "低因"),
            price: "$19",
            disabled: true,
            disabled_reason: kui::tr(ui, "Back in stock October 14", "10 月 14 日补货"),
        },
    ];

    let del_items: RadioCardOption[4] = [
        RadioCardOption {
            key: "standard",
            label: kui::tr(ui, "Standard", "标准配送"),
            detail: kui::tr(ui, "5 to 7 business days", "5 至 7 个工作日"),
            price: kui::tr(ui, "Free", "免费"),
        },
        RadioCardOption {
            key: "express",
            label: kui::tr(ui, "Express", "快递"),
            detail: kui::tr(ui, "2 business days", "2 个工作日"),
            price: "$12",
        },
        RadioCardOption {
            key: "overnight",
            label: kui::tr(ui, "Overnight", "次日送达"),
            detail: kui::tr(ui, "Tomorrow by 10 am", "明天上午 10 点前"),
            price: "$29",
        },
        RadioCardOption {
            key: "pickup",
            label: kui::tr(ui, "Pickup", "自取"),
            price: kui::tr(ui, "Free", "免费"),
            disabled: true,
            disabled_reason: kui::tr(ui, "Not available for your address", "你的地址暂不支持"),
        },
    ];

    var rc_plan = new("plan", kui::tr(ui, "Plan", "方案"), RadioCardLayout.Grid, plan_sel);
    let plan_el, _ = rc_plan.render(ui, plan_items);

    var rc_del = new("delivery", kui::tr(ui, "Delivery", "配送"), RadioCardLayout.List, del_sel);
    let del_el, _ = rc_del.render(ui, del_items);

    {
        let sp2 .= ui.state_of(s_plan);
        sp2.int_val = rc_plan.selected;
    }
    {
        let sd2 .= ui.state_of(s_del);
        sd2.int_val = rc_del.selected;
    }

    kui_ui::div(ui)
        .w_full().max_w(640.0)
        .flex_col().gap(20.0)
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Plan", "方案")).text_size(14.0).font_medium().text_color(colors.foreground))
                .child(plan_el)
        )
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Delivery", "配送")).text_size(14.0).font_medium().text_color(colors.foreground))
                .child(del_el)
        )
}
