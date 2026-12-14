// MoneyInput — Minor-unit currency input with multi-currency picker, quick-add chips, limit refusal kick, and transfer card demo.
// Source-to-source pure-K translation of KUI registry/src/components/money_input.rs and apps/story/src/extra_story/inputs.rs.

namespace kui_money_input;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.currency;
import primitives.editor;
import primitives.glyph;
import components.pro_chrome;

struct MoneyChanged {
    minor: i64 = 0,
}

struct CurrencySpec {
    code: const u8[:],
    symbol: const u8[:],
    name: const u8[:],
    precision: i64 = 2,
}

struct MoneyInput {
    id_str: const u8[:],
    label: const u8[:] = "",
    description: const u8[:] = "",
    currency_idx: i64 = 0,
    currencies: CurrencySpec[4],
    menu_open: bool = false,
    value: i64 = 4200,
    min_val: i64 = 0,
    max_val: i64 = 248000,
    editor: kui::Editor = kui::Editor { id: 0, .. },
    error: bool = false,
    disabled: bool = false,
    chips: i64[..4] = [],
    kick_at: f64 = -10.0,
    kick_dir: f32 = 1.0,
    refused_at: f64 = -10.0,
}

fn pow10_i64(p: i64) -> i64 {
    var r: i64 = 1;
    let n = clamp(p, 0, 9);
    for _ in 0..n { r *= 10; }
    r
}

fn group_whole_buf(whole_val: i64) -> u8[..32] {
    var out: u8[..32] = [];
    let s = str(whole_val);
    for i in 0..s.len {
        if i > 0 && ((s.len - i) % 3) == 0 && out.len < 32 {
            out.push(',');
        }
        if out.len < 32 { out.push(s[i]); }
    }
    out
}

fn decimal_grouped(value: i64, precision: i64) -> u8[..40] {
    var out: u8[..40] = [];
    let neg = value < 0;
    let a = if neg { -value } else { value };
    if neg { out.push('-'); }
    let prec = clamp(precision, 0, 6);
    if prec == 0 {
        out.append(group_whole_buf(a));
        return out;
    }
    let scale = pow10_i64(prec);
    let whole = a / scale;
    let frac = a % scale;
    out.append(group_whole_buf(whole));
    out.push('.');
    let fstr = str(frac);
    for _ in fstr.len..prec {
        if out.len < 40 { out.push('0'); }
    }
    let room = min(40 - out.len, fstr.len);
    if room > 0 { out.append(fstr[0..room]); }
    out
}

fn parse_minor(raw: const u8[:], precision: i64) -> i64, bool {
    let prec = clamp(precision, 0, 6);
    var cleaned: u8[..40] = [];
    for b in raw {
        if b != ',' && b != ' ' && b != '\t' && cleaned.len < 40 {
            cleaned.push(b);
        }
    }
    if cleaned.len == 0 { return 0, false; }
    var i: i64 = 0;
    var neg = false;
    if cleaned[0] == '-' { neg = true; i = 1; }
    var whole: i64 = 0;
    var whole_digits: i64 = 0;
    while i < cleaned.len && cleaned[i] != '.' {
        if cleaned[i] < '0' || cleaned[i] > '9' { return 0, false; }
        whole = whole * 10 + (cleaned[i] - '0');
        whole_digits += 1;
        i += 1;
    }
    if whole_digits == 0 { return 0, false; }
    var frac: i64 = 0;
    var frac_digits: i64 = 0;
    if i < cleaned.len && cleaned[i] == '.' {
        i += 1;
        while i < cleaned.len {
            if cleaned[i] < '0' || cleaned[i] > '9' { return 0, false; }
            frac = frac * 10 + (cleaned[i] - '0');
            frac_digits += 1;
            i += 1;
        }
    }
    if frac_digits > prec { return 0, false; }
    let scale = pow10_i64(prec);
    let frac_scaled = frac * pow10_i64(prec - frac_digits);
    let total = whole * scale + frac_scaled;
    return (if neg { -total } else { total }), true;
}

fn rescale_minor(val: i64, from_p: i64, to_p: i64) -> i64 {
    if from_p == to_p { return val; }
    if to_p > from_p {
        return val * pow10_i64(to_p - from_p);
    }
    let div = pow10_i64(from_p - to_p);
    if div <= 0 { return val; }
    val / div
}

fn default_currencies() -> CurrencySpec[4] {
    [
        CurrencySpec { code: "USD", symbol: "$", name: "US Dollar", precision: 2 },
        CurrencySpec { code: "EUR", symbol: "€", name: "Euro", precision: 2 },
        CurrencySpec { code: "GBP", symbol: "£", name: "British Pound", precision: 2 },
        CurrencySpec { code: "JPY", symbol: "¥", name: "Japanese Yen", precision: 0 },
    ]
}

fn new(id_str: const u8[:], label: const u8[:], value: i64, min_v: i64, max_v: i64) -> MoneyInput {
    let lo = min(min_v, max_v);
    let hi = max(min_v, max_v);
    let clamped = clamp(value, lo, hi);
    var mi = MoneyInput {
        id_str: id_str,
        label: label,
        currencies: default_currencies(),
        value: clamped,
        min_val: lo,
        max_val: hi,
        editor: kui::editor_new(str(id_str, "-ed"), kui::InputMode.Single, "0.00"),
        ..
    };
    mi.editor.set_text(decimal_grouped(clamped, 2));
    mi
}

fn active_spec(mi: const MoneyInput&) -> CurrencySpec {
    mi.currencies[clamp(mi.currency_idx, 0, 3)]
}

fn set_minor(mi: MoneyInput&, next_v: i64) -> bool {
    let clamped = clamp(next_v, mi.min_val, mi.max_val);
    mi.error = next_v != clamped;
    let changed = clamped != mi.value;
    mi.value = clamped;
    let prec = mi.active_spec().precision;
    mi.editor.set_text(decimal_grouped(clamped, prec));
    changed
}

fn refuse(mi: MoneyInput&, toward: f32, now: f64) {
    mi.kick_at = now;
    mi.kick_dir = toward;
    mi.refused_at = now;
}

fn nudge(mi: MoneyInput&, delta: i64, now: f64) -> bool {
    let from = mi.value;
    let next = from + delta;
    if next > mi.max_val {
        var changed = false;
        if from < mi.max_val { changed = mi.set_minor(mi.max_val); }
        mi.refuse(1.0, now);
        return changed;
    }
    if next < mi.min_val {
        if from <= mi.min_val {
            mi.refuse(-1.0, now);
            return false;
        }
        return mi.set_minor(mi.min_val);
    }
    mi.set_minor(next)
}

fn select_currency(mi: MoneyInput&, idx: i64) -> bool {
    let ci = clamp(idx, 0, 3);
    let old_p = mi.active_spec().precision;
    let new_p = mi.currencies[ci].precision;
    let converted = rescale_minor(mi.value, old_p, new_p);
    mi.currency_idx = ci;
    mi.menu_open = false;
    mi.set_minor(clamp(converted, mi.min_val, mi.max_val))
}

fn render(mi: MoneyInput&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let warning = kui::theme_global().tokens.colors.warning;
    let base = kui_ui::eid_hash(mi.id_str);
    let curr_btn_id = kui_ui::eid_child(base, "money-currency-trigger");
    var changed = false;

    let spec = mi.active_spec();
    let scale_factor = pow10_i64(spec.precision);

    // Handle currency dropdown toggle & selection
    if !mi.disabled && ui.was_clicked(curr_btn_id) {
        mi.menu_open = !mi.menu_open;
    }
    if mi.menu_open && !mi.disabled {
        for i in 0..4 {
            let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "money-currency-opt"), i);
            if ui.was_clicked(opt_id) {
                if mi.select_currency(i) { changed = true; }
                break;
            }
        }
    }

    // Handle quick-add chip clicks
    let at_max = mi.value >= mi.max_val;
    for i in 0..mi.chips.len {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "add"), i);
        if !mi.disabled && ui.was_clicked(cid) {
            let amount = rescale_minor(mi.chips[i], 2, mi.active_spec().precision);
            if at_max {
                mi.refuse(1.0, now);
            } else if mi.nudge(amount, now) {
                changed = true;
            }
        }
    }

    // Handle editor keyboard input
    if !mi.disabled {
        if ui.is_focused(mi.editor.id) {
            if ui.key_pressed_named("Up") {
                if mi.nudge(scale_factor, now) { changed = true; }
            } else if ui.key_pressed_named("Down") {
                if mi.nudge(-scale_factor, now) { changed = true; }
            }
        }
        let ev = mi.editor.handle_input(ui);
        if ev == kui::EditEvent.Submitted || ev == kui::EditEvent.Cancelled {
            let parsed, ok = parse_minor(mi.editor.text_value(), mi.active_spec().precision);
            if ok && parsed >= mi.min_val && parsed <= mi.max_val {
                if mi.set_minor(parsed) { changed = true; }
            } else {
                mi.error = true;
                mi.editor.set_text(decimal_grouped(mi.value, mi.active_spec().precision));
            }
        }
    }

    // Refusal strain kick & range warning flash
    let kick_age = if rm { 1.0 } else { (now - mi.kick_at) as f32 };
    let kick_x: f32 = if kick_age >= 0.0 && kick_age < 0.42 {
        ui.request_animation_frame();
        let t = kick_age / 0.42;
        mi.kick_dir * 10.0 * sin(t * PI) * (1.0 - t)
    } else {
        0.0
    };
    let ref_age = (now - mi.refused_at) as f32;
    let flash_range = ref_age >= 0.0 && ref_age < 1.4;
    if flash_range && !rm { ui.request_animation_frame(); }

    let spec_now = mi.active_spec();
    let focused = ui.is_focused(mi.editor.id);
    let fmt_now = decimal_grouped(mi.value, spec_now.precision);
    let shown_txt = if focused { mi.editor.text_value() } else { fmt_now };
    let sym_ref = kui::currency_symbol(spec_now.code, "en-US");
    let _ = sym_ref;

    var ed_box = kui_ui::div(ui)
        .id_u64(mi.editor.id)
        .role(kgpui::Role.TextInput)
        .aria_label(mi.label)
        .tab_index(if mi.disabled { -1 } else { 0 })
        .flex_1()
        .min_w(0.0)
        .h(38.0)
        .flex_row()
        .items_center()
        .cursor_text()
        .child(
            kui_ui::text_el(ui, shown_txt)
                .text_size(28.0)
                .font_medium()
                .text_color(p.ink)
                .truncate()
        );
    if focused {
        ed_box = ed_box.child(kui_ui::div(ui).w(2.0).h(28.0).ml(2.0).bg(p.bright));
    }

    let curr_aria = str(kui::tr(ui, "Currency", "币种"), ": ", spec_now.code);
    let curr_trigger = kui_ui::div(ui)
        .id_u64(curr_btn_id)
        .role(kgpui::Role.Button)
        .aria_label(curr_aria)
        .expanded(mi.menu_open)
        .tab_index(0)
        .flex_none()
        .h(36.0)
        .pl(12.0)
        .pr(8.0)
        .gap(4.0)
        .rounded(r)
        .bg(if mi.menu_open { p.tray } else { kgpui::transparent_black() })
        .hover_bg(p.tray)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(kui_ui::text_el(ui, spec_now.code).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui::glyph_icon(ui, if mi.menu_open { kui::Glyph.Up } else { kui::Glyph.Down }, 15.0, p.faint));

    let bdr_col = if mi.error { p.danger } else if focused { p.ink } else { p.faint };
    var field = kui_ui::div(ui)
        .w_full()
        .h(74.0)
        .pl(18.0)
        .pr(8.0)
        .gap(8.0)
        .rounded(r)
        .border_1()
        .border_color(bdr_col)
        .bg(if mi.disabled { p.tray } else { p.panel })
        .flex_row()
        .items_center()
        .child(
            kui_ui::div(ui)
                .relative()
                .left(kick_x)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(3.0)
                .child(kui_ui::text_el(ui, spec_now.symbol).text_size(28.0).font_medium().text_color(p.secondary).flex_none())
                .child(ed_box)
        )
        .child(curr_trigger);
    if mi.disabled { field = field.opacity(0.5); }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(360.0)
        .flex_col()
        .gap(8.0)
        .child(kui_ui::text_el(ui, mi.label).text_size(14.0).font_medium().text_color(p.ink))
        .child(field);

    // Multi-currency dropdown menu
    if mi.menu_open && !mi.disabled {
        var menu = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "money-currency-menu"))
            .role(kgpui::Role.ListBox)
            .aria_label(kui::tr(ui, "Currency", "币种"))
            .w(256.0)
            .p(6.0)
            .rounded(r)
            .border_1()
            .border_color(p.line)
            .bg(p.panel)
            .shadow_lg()
            .flex_col()
            .gap(2.0);
        for i in 0..4 {
            let sp = mi.currencies[i];
            let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "money-currency-opt"), i);
            let sel = i == mi.currency_idx;
            var opt = kui_ui::div(ui)
                .id_u64(opt_id)
                .role(kgpui::Role.ListBoxOption)
                .aria_label(str(sp.code, " · ", sp.name))
                .selected(sel)
                .tab_index(0)
                .w_full()
                .h(36.0)
                .px_pad(10.0)
                .gap(10.0)
                .rounded(r)
                .bg(if sel { p.ink.opacity(0.065) } else { kgpui::transparent_black() })
                .hover_bg(p.ink.opacity(0.065))
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(kui_ui::div(ui).w(20.0).child(kui_ui::text_el(ui, sp.symbol).text_size(13.5).text_color(p.faint)))
                        .child(kui_ui::text_el(ui, sp.code).text_size(13.0).font_medium().text_color(if sel { p.ink } else { p.secondary }))
                        .child(kui_ui::text_el(ui, sp.name).text_size(12.0).text_color(p.faint))
                );
            if sel {
                opt = opt.child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.ink));
            }
            menu = menu.child(opt);
        }
        root = root.child(
            kui_ui::div(ui).w_full().flex_row().justify_end().child(menu)
        );
    }

    // Quick-add chips + allowed range text
    var chips_row = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(6.0);
    let sf_now = pow10_i64(spec_now.precision);
    for i in 0..mi.chips.len {
        let cid = kui_ui::eid_index(kui_ui::eid_child(base, "add"), i);
        let scaled = rescale_minor(mi.chips[i], 2, spec_now.precision);
        let major = scaled / max(1, sf_now);
        let lbl: u8[>..] = if (scaled % max(1, sf_now)) == 0 && major > 0 {
            str("+", spec_now.symbol, group_whole_buf(major))
        } else {
            str("+", spec_now.symbol, decimal_grouped(scaled, spec_now.precision))
        };
        var chip = kui_ui::div(ui)
            .id_u64(cid)
            .role(kgpui::Role.Button)
            .aria_label(lbl)
            .tab_index(if mi.disabled { -1 } else { 0 })
            .flex_none()
            .h(30.0)
            .px_pad(11.0)
            .rounded(r)
            .border_1()
            .border_color(p.line)
            .bg(p.panel)
            .hover_bg(p.tray)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .child(kui_ui::text_el(ui, lbl).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
        if mi.disabled || at_max { chip = chip.opacity(0.45); }
        chips_row = chips_row.child(chip);
    }

    let min_txt = decimal_grouped(mi.min_val, spec_now.precision);
    let max_txt = decimal_grouped(mi.max_val, spec_now.precision);
    let range_txt = str(spec_now.symbol, min_txt, " to ", spec_now.symbol, max_txt);

    let bar = kui_ui::div(ui)
        .w_full()
        .mt(4.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(6.0)
        .child(chips_row)
        .child(
            kui_ui::text_el(ui, range_txt)
                .text_size(12.0)
                .text_color(if flash_range { warning } else { p.faint })
                .whitespace_nowrap()
        );
    root = root.child(bar);

    if mi.error {
        root = root.child(
            kui_ui::text_el(ui, kui::tr(ui, "Enter an amount within the allowed range.", "请输入允许范围内的金额。"))
                .text_size(12.0)
                .text_color(p.danger)
        );
    } else if mi.description.len > 0 {
        root = root.child(kui_ui::text_el(ui, mi.description).text_size(12.0).text_color(p.faint));
    }

    return root, changed;
}

var g_mi: MoneyInput = MoneyInput {
    id_str: "money-input",
    currencies: [
        CurrencySpec { code: "USD", symbol: "$", name: "US Dollar", precision: 2 },
        CurrencySpec { code: "EUR", symbol: "€", name: "Euro", precision: 2 },
        CurrencySpec { code: "GBP", symbol: "£", name: "British Pound", precision: 2 },
        CurrencySpec { code: "JPY", symbol: "¥", name: "Japanese Yen", precision: 0 },
    ],
    ..
};
var g_paid: bool = false;
var g_init: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_init {
        g_init = true;
        g_mi = new("money-input", "Amount", 4200, 0, 248000);
        g_mi.chips.push(2000);
        g_mi.chips.push(5000);
        g_mi.chips.push(10000);
        g_paid = false;
    }
    g_mi.label = kui::tr(ui, "Amount", "金额");

    let p = kui::paint_get();
    let r = kui::surface_radius();
    let pay_id = kui_ui::eid_hash("transfer-pay");
    if ui.was_clicked(pay_id) {
        g_paid = !g_paid;
    }

    let field_el, changed = g_mi.render(ui);
    if changed { g_paid = false; }

    let sp = g_mi.active_spec();
    let formatted = str(sp.symbol, decimal_grouped(g_mi.value, sp.precision));
    let pay_lbl: u8[>..] = if g_paid {
        str(kui::tr(ui, "Paid", "已支付"), " · ", formatted)
    } else {
        str(kui::tr(ui, "Pay", "支付"), " ", formatted)
    };

    let pay_bg = if g_paid { p.panel.blend(p.success.opacity(0.12)) } else { p.bright };
    let pay_fg = if g_paid { p.ink } else { p.inverse };

    var pay_btn = kui_ui::div(ui)
        .id_u64(pay_id)
        .role(kgpui::Role.Button)
        .aria_label(pay_lbl)
        .tab_index(0)
        .w_full()
        .h(40.0)
        .rounded(r)
        .bg(pay_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(6.0);
    if g_paid {
        pay_btn = pay_btn.border_1().border_color(p.success.opacity(0.40))
            .child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.success));
    }
    pay_btn = pay_btn.child(kui_ui::text_el(ui, pay_lbl).text_size(14.0).font_medium().text_color(pay_fg).whitespace_nowrap());

    let card = kui_ui::div(ui)
        .w_full()
        .max_w(440.0)
        .p(22.0)
        .rounded(r)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .items_center()
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(360.0)
                .flex_col()
                .gap(16.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .pb(14.0)
                        .border_b_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .gap(12.0)
                        .child(kui::pro_person_avatar(ui, "Jasmine Brooks", 38.0, false, kui::ProPresence.Hidden))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .gap(2.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Pay Jasmine Brooks", "向 Jasmine Brooks 付款")).text_size(14.5).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Studio lunch, Thursday", "周四工作室午餐")).text_size(12.5).text_color(p.secondary))
                        )
                )
                .child(field_el)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Balance $2,480.00", "可用余额 $2,480.00")).text_size(12.5).text_color(p.secondary))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Instant · No fee", "即时到账 · 免手续费")).text_size(12.5).text_color(p.faint))
                )
                .child(pay_btn)
        );

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(card)
}
