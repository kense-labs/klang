// BillingToggle — A two-period pricing control with stable, keyboard-accessible selection
// and a morphing savings badge. Preserves full capsule (`radius.full`) chrome.
// Source-to-source pure-K port of KUI registry/src/components/billing_toggle.rs & extra_story/inputs.rs.

namespace kui_billing_toggle;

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

enum BillingPeriod {
    Monthly,
    Annual,
}

struct BillingChanged {
    period: BillingPeriod,
}

struct BillingToggle {
    id_str: const u8[:],
    period: BillingPeriod = BillingPeriod.Annual,
    discount_label: const u8[:] = "Save 20%",
    monthly_label: const u8[:] = "",
    yearly_label: const u8[:] = "",
    label_str: const u8[:] = "",
    hide_label: bool = true,
    is_disabled: bool = false,
    slide: kui_ui::Slide = kui_ui::Slide {},
}

// Preserved public contract used by tests/all_components_test.k:
//   var bt = kui_billing_toggle::new("bt1", kui_billing_toggle::BillingPeriod.Annual, "Save 20%");
//   let bt_el, changed = bt.render(ui);
fn new(
    id: const u8[:],
    initial: BillingPeriod = BillingPeriod.Annual,
    discount: const u8[:] = "Save 20%",
) -> BillingToggle {
    let v: f32 = if initial == BillingPeriod.Annual { 1.0 } else { 0.0 };
    BillingToggle {
        id_str: id,
        period: initial,
        discount_label: discount,
        monthly_label: "",
        yearly_label: "",
        label_str: "",
        hide_label: true,
        is_disabled: false,
        slide: kui_ui::slide_new(v),
    }
}

fn with_labels(bt: BillingToggle, monthly: const u8[:], yearly: const u8[:]) -> BillingToggle {
    BillingToggle { monthly_label: monthly, yearly_label: yearly, ..bt }
}

fn with_savings(bt: BillingToggle, badge: const u8[:]) -> BillingToggle {
    BillingToggle { discount_label: badge, ..bt }
}

fn with_disabled(bt: BillingToggle, disabled: bool) -> BillingToggle {
    BillingToggle { is_disabled: disabled, ..bt }
}

fn render(bt: BillingToggle&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    let full_r = kui::theme_global().tokens.radius.full;
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(bt.id_str);
    let m_id = kui_ui::eid_child(base, "monthly");
    let a_id = kui_ui::eid_child(base, "annual");
    var changed = false;

    if !bt.is_disabled {
        if ui.was_clicked(m_id) && bt.period != BillingPeriod.Monthly {
            bt.period = BillingPeriod.Monthly;
            changed = true;
        }
        if ui.was_clicked(a_id) && bt.period != BillingPeriod.Annual {
            bt.period = BillingPeriod.Annual;
            changed = true;
        }
    }

    let is_annual = bt.period == BillingPeriod.Annual;
    let monthly_lbl: const u8[:] = if bt.monthly_label.len > 0 {
        bt.monthly_label
    } else {
        kui::tr(ui, "Monthly", "按月")
    };
    let annual_lbl: const u8[:] = if bt.yearly_label.len > 0 {
        bt.yearly_label
    } else {
        kui::tr(ui, "Yearly", "按年")
    };

    let mw = max(78.0, ceil(kui_ui::measure_text_width(monthly_lbl, 14.0, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Medium) + 28.0));
    let badge_w: f32 = if bt.discount_label.len > 0 {
        ceil(kui_ui::measure_text_width(bt.discount_label, 12.0, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Medium) + 18.0)
    } else {
        0.0
    };
    let aw = max(96.0, ceil(kui_ui::measure_text_width(annual_lbl, 14.0, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Medium) + 28.0 + (if badge_w > 0.0 { badge_w + 8.0 } else { 0.0 })));

    var t: f32 = if is_annual { 1.0 } else { 0.0 };
    var badge_age: f32 = 0.24;
    var needs_anim = false;
    {
        let st .= ui.state_of(base);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide.reset(if is_annual { 1.0 } else { 0.0 });
        }
        if changed {
            st.clock.restart(rm);
        }
        st.primary_slide.duration(if is_annual { 1.0 } else { 0.0 }, 0.34, rm);
        let t_raw, active = st.primary_slide.value(rm);
        let ba, b_anim = st.clock.time(0.24, rm);
        t = kui_ui::clamp01(t_raw);
        badge_age = ba;
        needs_anim = active || b_anim;
    }
    if needs_anim { ui.request_animation_frame(); }

    let pill_x = 3.0 + t * mw;
    let pill_w = mw + t * (aw - mw);
    let pill = kui_ui::div(ui)
        .absolute().left(pill_x).top(3.0).w(pill_w).h(34.0)
        .rounded(full_r)
        .bg(p.panel)
        .border_1().border_color(if dark { p.line } else { p.line.opacity(0.72) })
        .shadow_sm();

    let seg_m = kui_ui::div(ui)
        .id_u64(m_id)
        .role(kgpui::Role.RadioButton)
        .aria_label(monthly_lbl)
        .tab_index(if !is_annual && !bt.is_disabled { 0 } else { -1 })
        .checked(!is_annual)
        .flex_none().w(mw).h(34.0)
        .flex_row().items_center().justify_center()
        .rounded(full_r)
        .bg(kgpui::transparent_black())
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, monthly_lbl)
                .text_size(14.0).font_medium()
                .text_color(if !is_annual { p.ink } else { p.faint })
                .whitespace_nowrap()
        );

    var seg_a = kui_ui::div(ui)
        .id_u64(a_id)
        .role(kgpui::Role.RadioButton)
        .aria_label(annual_lbl)
        .tab_index(if is_annual && !bt.is_disabled { 0 } else { -1 })
        .checked(is_annual)
        .flex_none().w(aw).h(34.0)
        .pl(14.0).pr(if badge_w > 0.0 { 5.0 } else { 14.0 })
        .flex_row().items_center().justify_center().gap(8.0)
        .rounded(full_r)
        .bg(kgpui::transparent_black())
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(
            kui_ui::text_el(ui, annual_lbl)
                .text_size(14.0).font_medium()
                .text_color(if is_annual { p.ink } else { p.faint })
                .whitespace_nowrap()
        );

    if bt.discount_label.len > 0 {
        let tint = kui_ui::standard_ease(kui_ui::clamp01(badge_age / 0.24));
        let shown_tint = if is_annual { tint } else { 1.0 - tint };
        let rest_bg = p.ink.opacity(0.06);
        let on_bg = p.success.opacity(if dark { 0.18 } else { 0.13 });
        let on_fg = if dark { p.success } else { p.ink.blend(p.success.opacity(0.88)) };
        seg_a = seg_a.child(
            kui_ui::div(ui)
                .flex_none().h(24.0).w(badge_w).px_pad(8.0)
                .rounded(full_r)
                .bg(rest_bg.blend(on_bg.opacity(shown_tint)))
                .flex_row().items_center().justify_center()
                .child(
                    kui_ui::text_el(ui, bt.discount_label)
                        .text_size(12.0).font_medium()
                        .text_color(p.secondary.blend(on_fg.opacity(shown_tint)))
                        .whitespace_nowrap()
                )
        );
    }

    var track = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.RadioGroup)
        .aria_label(if bt.label_str.len > 0 { bt.label_str } else { kui::tr(ui, "Billing period", "计费周期") })
        .relative().flex_none()
        .flex_row().items_center()
        .p(3.0)
        .rounded(full_r)
        .bg(p.tray)
        .border_1().border_color(p.line)
        .child(pill)
        .child(seg_m)
        .child(seg_a);
    if bt.is_disabled {
        track = track.opacity(0.45);
    }

    return track, changed;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:billing-toggle");

    var is_yearly = false;
    {
        let st .= ui.state_of(sid);
        is_yearly = st.bool_val;
    }

    var bt = new(
        "billing-period",
        if is_yearly { BillingPeriod.Annual } else { BillingPeriod.Monthly },
        kui::tr(ui, "Save 20%", "节省 20%"),
    ).with_labels(kui::tr(ui, "Monthly", "按月"), kui::tr(ui, "Yearly", "按年"));
    let toggle_el, _ = bt.render(ui);
    is_yearly = bt.period == BillingPeriod.Annual;
    {
        let st2 .= ui.state_of(sid);
        st2.bool_val = is_yearly;
    }

    let names: (const u8[:])[3] = [
        kui::tr(ui, "Solo", "个人版"),
        kui::tr(ui, "Team", "团队版"),
        kui::tr(ui, "Company", "企业版"),
    ];
    let descs: (const u8[:])[3] = [
        kui::tr(ui, "One person, every device", "单人使用，覆盖所有设备"),
        kui::tr(ui, "Shared spaces for up to 20", "最多 20 人的共享空间"),
        kui::tr(ui, "SSO, audit log, and admin roles", "单点登录、审计日志与管理员权限"),
    ];
    let mo_prices: i64[3] = [10, 20, 40];
    let yr_prices: i64[3] = [8, 16, 32];
    let billed_yr: i64[3] = [96, 192, 384];

    var rows = kui_ui::div(ui).w_full().flex_col();
    for i in 0..3 {
        let shown = if is_yearly { yr_prices[i] } else { mo_prices[i] };
        let note_str: u8[>..] = if is_yearly {
            if ui.chinese { str("按年计费 $", billed_yr[i]) } else { str("$", billed_yr[i], " billed yearly") }
        } else {
            str(kui::tr(ui, "Billed monthly", "按月计费"))
        };

        var price_row = kui_ui::div(ui).flex_row().items_end().gap(5.0);
        if is_yearly {
            price_row = price_row.child(
                kui_ui::text_el(ui, str("$", mo_prices[i]))
                    .text_size(13.0).text_color(p.faint).whitespace_nowrap()
            );
        }
        price_row = price_row
            .child(kui_ui::text_el(ui, str("$", shown)).text_size(18.0).font_semibold().text_color(p.ink).whitespace_nowrap())
            .child(kui_ui::text_el(ui, kui::tr(ui, "/mo", "/月")).text_size(12.0).text_color(p.faint).whitespace_nowrap());

        var row = kui_ui::div(ui)
            .w_full().py_pad(14.0).px_pad(20.0)
            .flex_row().items_center().justify_between().gap(12.0)
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0)
                    .child(kui_ui::text_el(ui, names[i]).text_size(14.5).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, descs[i]).text_size(12.5).text_color(p.secondary))
            )
            .child(
                kui_ui::div(ui).flex_none().flex_col().items_end().gap(2.0)
                    .child(price_row)
                    .child(kui_ui::text_el(ui, note_str).text_size(11.5).text_color(if is_yearly { p.secondary } else { p.faint }).whitespace_nowrap())
            );
        if i > 0 { row = row.border_t_1().border_color(p.line); }
        rows = rows.child(row);
    }

    kui_ui::div(ui)
        .w_full().max_w(520.0)
        .rounded(r).border_1().border_color(p.line).bg(p.panel).overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full().px_pad(20.0).py_pad(16.0)
                .border_b_1().border_color(p.line)
                .flex_row().flex_wrap().items_center().justify_between().gap(12.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Plans", "套餐方案")).text_size(16.0).font_semibold().text_color(p.ink).whitespace_nowrap())
                .child(toggle_el)
        )
        .child(rows)
}
