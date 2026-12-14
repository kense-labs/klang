// PhoneInput — International phone entry with 49 country flags, searchable country/calling-code picker, and live validation.
// Source-to-source pure-K translation of KUI registry/src/components/phone_input.rs and apps/story/src/family_story/forms.rs.

namespace kui_phone_input;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.glyph;
import primitives.phone_flags;

struct CountryEntry {
    iso: const u8[:],
    en: const u8[:],
    zh: const u8[:],
    dial: const u8[:],
    sample: const u8[:],
}

struct PhoneValue {
    country: const u8[:],
    national: u8[..32] = [],
    international: u8[..40] = [],
    possible: bool = false,
}

struct PhoneInput {
    id_str: const u8[:],
    label: const u8[:] = "",
    country: i64 = 47,
    edit: kui::Editor = kui::Editor { id: 0, .. },
    query: kui::Editor = kui::Editor { id: 0, .. },
    open: bool = false,
    active: i64 = 47,
    scroll_top: i64 = 0,
    notice: u8[..96] = [],
}

fn country_count() -> i64 { 49 }

fn country_at(i: i64) -> CountryEntry {
    match i {
        0 => CountryEntry { iso: "AR", en: "Argentina", zh: "阿根廷", dial: "+54", sample: "11 2345-6789" },
        1 => CountryEntry { iso: "AU", en: "Australia", zh: "澳大利亚", dial: "+61", sample: "412 345 678" },
        2 => CountryEntry { iso: "AT", en: "Austria", zh: "奥地利", dial: "+43", sample: "664 1234567" },
        3 => CountryEntry { iso: "BE", en: "Belgium", zh: "比利时", dial: "+32", sample: "470 12 34 56" },
        4 => CountryEntry { iso: "BR", en: "Brazil", zh: "巴西", dial: "+55", sample: "(11) 96123-4567" },
        5 => CountryEntry { iso: "CA", en: "Canada", zh: "加拿大", dial: "+1", sample: "(506) 555-0123" },
        6 => CountryEntry { iso: "CL", en: "Chile", zh: "智利", dial: "+56", sample: "2 2123 4567" },
        7 => CountryEntry { iso: "CN", en: "China", zh: "中国", dial: "+86", sample: "131 2345 6789" },
        8 => CountryEntry { iso: "CO", en: "Colombia", zh: "哥伦比亚", dial: "+57", sample: "321 123 4567" },
        9 => CountryEntry { iso: "CZ", en: "Czechia", zh: "捷克", dial: "+420", sample: "601 123 456" },
        10 => CountryEntry { iso: "DK", en: "Denmark", zh: "丹麦", dial: "+45", sample: "32 12 34 56" },
        11 => CountryEntry { iso: "EG", en: "Egypt", zh: "埃及", dial: "+20", sample: "100 123 4567" },
        12 => CountryEntry { iso: "FI", en: "Finland", zh: "芬兰", dial: "+358", sample: "41 234 5678" },
        13 => CountryEntry { iso: "FR", en: "France", zh: "法国", dial: "+33", sample: "6 12 34 56 78" },
        14 => CountryEntry { iso: "DE", en: "Germany", zh: "德国", dial: "+49", sample: "151 23456789" },
        15 => CountryEntry { iso: "GR", en: "Greece", zh: "希腊", dial: "+30", sample: "691 234 5678" },
        16 => CountryEntry { iso: "HK", en: "Hong Kong", zh: "中国香港", dial: "+852", sample: "5123 4567" },
        17 => CountryEntry { iso: "IN", en: "India", zh: "印度", dial: "+91", sample: "81234-56789" },
        18 => CountryEntry { iso: "ID", en: "Indonesia", zh: "印度尼西亚", dial: "+62", sample: "812-3456-7890" },
        19 => CountryEntry { iso: "IE", en: "Ireland", zh: "爱尔兰", dial: "+353", sample: "85 012 3456" },
        20 => CountryEntry { iso: "IL", en: "Israel", zh: "以色列", dial: "+972", sample: "50-234-5678" },
        21 => CountryEntry { iso: "IT", en: "Italy", zh: "意大利", dial: "+39", sample: "312 345 6789" },
        22 => CountryEntry { iso: "JP", en: "Japan", zh: "日本", dial: "+81", sample: "90-1234-5678" },
        23 => CountryEntry { iso: "KE", en: "Kenya", zh: "肯尼亚", dial: "+254", sample: "712 123456" },
        24 => CountryEntry { iso: "MX", en: "Mexico", zh: "墨西哥", dial: "+52", sample: "22 2123 4567" },
        25 => CountryEntry { iso: "NL", en: "Netherlands", zh: "荷兰", dial: "+31", sample: "6 12345678" },
        26 => CountryEntry { iso: "NZ", en: "New Zealand", zh: "新西兰", dial: "+64", sample: "21 123 4567" },
        27 => CountryEntry { iso: "NG", en: "Nigeria", zh: "尼日利亚", dial: "+234", sample: "802 123 4567" },
        28 => CountryEntry { iso: "NO", en: "Norway", zh: "挪威", dial: "+47", sample: "406 12 345" },
        29 => CountryEntry { iso: "PK", en: "Pakistan", zh: "巴基斯坦", dial: "+92", sample: "301 2345678" },
        30 => CountryEntry { iso: "PE", en: "Peru", zh: "秘鲁", dial: "+51", sample: "912 345 678" },
        31 => CountryEntry { iso: "PH", en: "Philippines", zh: "菲律宾", dial: "+63", sample: "905 123 4567" },
        32 => CountryEntry { iso: "PL", en: "Poland", zh: "波兰", dial: "+48", sample: "512 345 678" },
        33 => CountryEntry { iso: "PT", en: "Portugal", zh: "葡萄牙", dial: "+351", sample: "912 345 678" },
        34 => CountryEntry { iso: "SA", en: "Saudi Arabia", zh: "沙特阿拉伯", dial: "+966", sample: "51 234 5678" },
        35 => CountryEntry { iso: "SG", en: "Singapore", zh: "新加坡", dial: "+65", sample: "8123 4567" },
        36 => CountryEntry { iso: "ZA", en: "South Africa", zh: "南非", dial: "+27", sample: "71 123 4567" },
        37 => CountryEntry { iso: "KR", en: "South Korea", zh: "韩国", dial: "+82", sample: "10-2000-0000" },
        38 => CountryEntry { iso: "ES", en: "Spain", zh: "西班牙", dial: "+34", sample: "612 34 56 78" },
        39 => CountryEntry { iso: "SE", en: "Sweden", zh: "瑞典", dial: "+46", sample: "70 123 45 67" },
        40 => CountryEntry { iso: "CH", en: "Switzerland", zh: "瑞士", dial: "+41", sample: "78 123 45 67" },
        41 => CountryEntry { iso: "TW", en: "Taiwan", zh: "中国台湾", dial: "+886", sample: "912 345 678" },
        42 => CountryEntry { iso: "TH", en: "Thailand", zh: "泰国", dial: "+66", sample: "81 234 5678" },
        43 => CountryEntry { iso: "TR", en: "Turkey", zh: "土耳其", dial: "+90", sample: "501 234 56 78" },
        44 => CountryEntry { iso: "UA", en: "Ukraine", zh: "乌克兰", dial: "+380", sample: "50 123 45 67" },
        45 => CountryEntry { iso: "AE", en: "United Arab Emirates", zh: "阿联酋", dial: "+971", sample: "50 123 4567" },
        46 => CountryEntry { iso: "GB", en: "United Kingdom", zh: "英国", dial: "+44", sample: "7400 123456" },
        47 => CountryEntry { iso: "US", en: "United States", zh: "美国", dial: "+1", sample: "(201) 555-0123" },
        _ => CountryEntry { iso: "VN", en: "Vietnam", zh: "越南", dial: "+84", sample: "91 234 56 78" },
    }
}

fn find_country_by_iso(iso: const u8[:]) -> i64 {
    for i in 0..country_count() {
        if country_at(i).iso == iso { return i; }
    }
    47
}

fn lower_ascii(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32; }
    c
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if lower_ascii(hay[i + j]) != lower_ascii(needle[j]) { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn phone_value(pi: const PhoneInput&) -> PhoneValue {
    let c = country_at(pi.country);
    let raw = pi.edit.text_value();
    var digits: u8[..32] = [];
    for b in raw {
        if b >= '0' && b <= '9' && digits.len < 32 { digits.push(b); }
    }
    var nat: u8[..32] = [];
    let dial_digits_start: i64 = if c.dial.len > 0 && c.dial[0] == '+' { 1 } else { 0 };
    let dial_digits = c.dial[dial_digits_start..c.dial.len];
    if raw.len > 0 && raw[0] == '+' && digits.len >= dial_digits.len && digits[0..dial_digits.len] == dial_digits {
        nat.append(digits[dial_digits.len..digits.len]);
    } else {
        nat.append(digits);
    }
    let possible = if c.iso == "US" || c.iso == "CA" {
        nat.len == 10
    } else if c.iso == "CN" {
        nat.len == 11
    } else {
        let max_len = 16 - c.dial.len;
        nat.len >= 4 && nat.len <= max_len
    };
    var intl: u8[..40] = [];
    intl.append(c.dial);
    let room = min(40 - intl.len, nat.len);
    if room > 0 { intl.append(nat[0..room]); }
    PhoneValue {
        country: c.iso,
        national: nat,
        international: intl,
        possible: possible,
    }
}

fn format_us_ca_if_complete(pi: PhoneInput&) {
    let val = pi.phone_value();
    if (val.country == "US" || val.country == "CA") && val.national.len == 10 {
        var fmt: u8[..32] = [];
        fmt.push('(');
        fmt.append(val.national[0..3]);
        fmt.append(") ");
        fmt.append(val.national[3..6]);
        fmt.push('-');
        fmt.append(val.national[6..10]);
        pi.edit.set_text(fmt);
    }
}

fn match_countries(q: const u8[:]) -> i64[..64] {
    var out: i64[..64] = [];
    for i in 0..country_count() {
        let c = country_at(i);
        if contains_ci(c.iso, q) || contains_ci(c.en, q) || contains_ci(c.zh, q) || contains_ci(c.dial, q) {
            out.push(i);
        }
    }
    out
}

fn flag_box(ui: kui_ui::Ui&, iso: const u8[:]) -> kui_ui::El {
    kui_ui::div(ui)
        .w(20.0)
        .h(16.0)
        .flex_none()
        .rounded(2.0)
        .overflow_hidden()
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::phone_flag_el(ui, iso, 20.0))
}

fn new(id_str: const u8[:], label: const u8[:], iso: const u8[:]) -> PhoneInput {
    let idx = find_country_by_iso(iso);
    let c = country_at(idx);
    PhoneInput {
        id_str: id_str,
        label: label,
        country: idx,
        edit: kui::editor_new(str(id_str, "-num"), kui::InputMode.Single, c.sample),
        query: kui::editor_new(str(id_str, "-q"), kui::InputMode.Search, "Country or calling code…"),
        open: false,
        active: idx,
        scroll_top: 0,
        ..
    }
}

fn choose_country(pi: PhoneInput&, idx: i64, ui: kui_ui::Ui&) {
    pi.country = clamp(idx, 0, country_count() - 1);
    pi.edit.placeholder = country_at(pi.country).sample;
    pi.open = false;
    pi.notice.resize(0);
    ui.set_focus(pi.edit.id, false);
}

fn render(pi: PhoneInput&, ui: kui_ui::Ui&) -> kui_ui::El, PhoneValue {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let base = kui_ui::eid_hash(pi.id_str);
    let trig_id = kui_ui::eid_child(base, "country");
    let up_id = kui_ui::eid_child(base, "scroll-up");
    let dn_id = kui_ui::eid_child(base, "scroll-dn");
    let c = country_at(pi.country);
    pi.edit.placeholder = c.sample;
    pi.query.placeholder = kui::tr(ui, "Country or calling code…", "国家、地区或区号…");

    // Trigger toggle
    if ui.was_clicked(trig_id) {
        pi.open = !pi.open;
        if pi.open {
            pi.query.set_text("");
            pi.active = pi.country;
            pi.scroll_top = max(0, pi.country - 3);
            ui.set_focus(pi.query.id, false);
        } else {
            ui.set_focus(trig_id, false);
        }
    }

    // Handle phone input typing
    let ed_ev = pi.edit.handle_input(ui);
    if ed_ev == kui::EditEvent.Changed {
        pi.notice.resize(0);
        // Auto-open picker if user types '+' in empty phone field
        if pi.edit.text_value() == "+" {
            pi.open = true;
            pi.query.set_text("+");
            pi.edit.set_text("");
            pi.active = 0;
            pi.scroll_top = 0;
            ui.set_focus(pi.query.id, false);
        } else {
            pi.format_us_ca_if_complete();
        }
    }

    // Handle query input and keyboard navigation when dropdown is open
    var matches = match_countries(pi.query.text_value());
    if pi.open {
        let q_ev = pi.query.handle_input(ui);
        if q_ev == kui::EditEvent.Changed {
            matches = match_countries(pi.query.text_value());
            pi.active = 0;
            pi.scroll_top = 0;
        } else if q_ev == kui::EditEvent.Cancelled {
            pi.open = false;
            ui.set_focus(trig_id, false);
        } else if q_ev == kui::EditEvent.Submitted && matches.len > 0 {
            let pick = clamp(pi.active, 0, matches.len - 1);
            pi.choose_country(matches[pick], ui);
        }
        if ui.is_focused(pi.query.id) && matches.len > 0 {
            if ui.key_pressed_named("Down") {
                pi.active = min(matches.len - 1, pi.active + 1);
            } else if ui.key_pressed_named("Up") {
                pi.active = max(0, pi.active - 1);
            }
        }
        if ui.was_clicked(up_id) {
            pi.scroll_top = max(0, pi.scroll_top - 4);
        }
        if ui.was_clicked(dn_id) {
            let max_top = max(0, matches.len - 6);
            pi.scroll_top = min(max_top, pi.scroll_top + 4);
        }
        // Check country option clicks
        let visible_n = min(6, matches.len);
        if pi.scroll_top > max(0, matches.len - visible_n) {
            pi.scroll_top = max(0, matches.len - visible_n);
        }
        for k in 0..visible_n {
            let m_idx = pi.scroll_top + k;
            let ci = matches[m_idx];
            let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "country-opt"), ci);
            if ui.was_clicked(opt_id) {
                pi.choose_country(ci, ui);
                break;
            }
            if ui.is_hovered(opt_id) {
                pi.active = m_idx;
            }
        }
    }

    let c_now = country_at(pi.country);
    let country_name_now = if ui.chinese { c_now.zh } else { c_now.en };
    let trig_aria = str(country_name_now, " ", c_now.dial);

    let trigger_btn = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(trig_aria)
        .expanded(pi.open)
        .tab_index(0)
        .flex_none()
        .h(34.0)
        .px_pad(8.0)
        .gap(6.0)
        .rounded(6.0)
        .bg(if pi.open { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(flag_box(ui, c_now.iso))
        .child(kui_ui::text_el(ui, c_now.dial).text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui::glyph_icon(ui, kui::Glyph.Down, 13.0, p.faint));

    let num_txt = pi.edit.text_value();
    let num_empty = num_txt.len == 0;
    let num_focused = ui.is_focused(pi.edit.id);
    var num_box = kui_ui::div(ui)
        .id_u64(pi.edit.id)
        .role(kgpui::Role.TextInput)
        .aria_label(pi.label)
        .tab_index(0)
        .flex_1()
        .min_w(0.0)
        .h(34.0)
        .px_pad(8.0)
        .flex_row()
        .items_center()
        .cursor_text()
        .child(
            kui_ui::text_el(ui, if num_empty { pi.edit.placeholder } else { num_txt })
                .text_size(14.0)
                .text_color(if num_empty { p.faint } else { p.ink })
                .truncate()
        );
    if num_focused {
        num_box = num_box.child(kui_ui::div(ui).w(1.5).h(16.0).ml(1.0).bg(p.bright));
    }

    let field_row = kui_ui::div(ui)
        .w_full()
        .h(44.0)
        .p(4.0)
        .gap(4.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(if num_focused || pi.open { p.faint } else { p.line })
        .flex_row()
        .items_center()
        .child(trigger_btn)
        .child(kui_ui::div(ui).w(1.0).h(20.0).bg(p.line).flex_none())
        .child(num_box);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .max_w(380.0)
        .flex_col()
        .gap(6.0)
        .child(kui_ui::text_el(ui, pi.label).text_size(14.0).font_medium().text_color(p.ink))
        .child(field_row);

    if pi.open {
        let q_txt = pi.query.text_value();
        let q_empty = q_txt.len == 0;
        let q_focused = ui.is_focused(pi.query.id);
        var q_input = kui_ui::div(ui)
            .id_u64(pi.query.id)
            .role(kgpui::Role.SearchInput)
            .aria_label(kui::tr(ui, "Find country", "搜索国家或地区"))
            .tab_index(0)
            .w_full()
            .h(32.0)
            .px_pad(10.0)
            .gap(6.0)
            .rounded(6.0)
            .bg(p.stage)
            .border_1()
            .border_color(if q_focused { p.faint } else { p.line })
            .flex_row()
            .items_center()
            .cursor_text()
            .child(kui::glyph_icon(ui, kui::Glyph.Search, 13.5, p.faint))
            .child(
                kui_ui::text_el(ui, if q_empty { pi.query.placeholder } else { q_txt })
                    .text_size(13.0)
                    .text_color(if q_empty { p.faint } else { p.ink })
                    .truncate()
            );
        if q_focused {
            q_input = q_input.child(kui_ui::div(ui).w(1.5).h(14.0).bg(p.bright));
        }

        var rows = kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "countries"))
            .role(kgpui::Role.ListBox)
            .aria_label(kui::tr(ui, "Countries", "国家或地区"))
            .w_full()
            .flex_col()
            .gap(2.0);

        if matches.len == 0 {
            rows = rows.child(
                kui_ui::div(ui)
                    .px_pad(10.0)
                    .py_pad(12.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "No countries found", "没有匹配的国家")).text_size(13.0).text_color(p.faint))
            );
        } else {
            let visible_n = min(6, matches.len);
            let start_i = clamp(pi.scroll_top, 0, max(0, matches.len - visible_n));
            for k in 0..visible_n {
                let m_idx = start_i + k;
                let ci = matches[m_idx];
                let item = country_at(ci);
                let opt_id = kui_ui::eid_index(kui_ui::eid_child(base, "country-opt"), ci);
                let is_sel = ci == pi.country;
                let is_act = m_idx == pi.active;
                let cname = if ui.chinese { item.zh } else { item.en };

                var check_slot = kui_ui::div(ui).size(16.0).flex_none().flex_row().items_center().justify_center();
                if is_sel {
                    check_slot = check_slot.child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.ink));
                }

                let opt_row = kui_ui::div(ui)
                    .id_u64(opt_id)
                    .role(kgpui::Role.ListBoxOption)
                    .aria_label(str(cname, " ", item.dial))
                    .selected(is_sel)
                    .tab_index(0)
                    .w_full()
                    .h(34.0)
                    .px_pad(10.0)
                    .gap(10.0)
                    .rounded(r)
                    .bg(if is_act || is_sel { p.hover } else { kgpui::transparent_black() })
                    .hover_bg(p.hover)
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .child(flag_box(ui, item.iso))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .child(kui_ui::text_el(ui, cname).text_size(13.0).font_medium().text_color(if is_act || is_sel { p.ink } else { p.secondary }).truncate())
                    )
                    .child(kui_ui::text_el(ui, item.dial).text_size(12.0).text_color(p.faint).flex_none().whitespace_nowrap())
                    .child(check_slot);
                rows = rows.child(opt_row);
            }

            if matches.len > 6 {
                let range_lbl = str(start_i + 1, "–", start_i + visible_n, " / ", matches.len);
                rows = rows.child(
                    kui_ui::div(ui)
                        .w_full()
                        .pt(4.0)
                        .border_t_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, range_lbl).text_size(11.0).text_color(p.faint))
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(4.0)
                                .child(
                                    kui_ui::div(ui)
                                        .id_u64(up_id).role(kgpui::Role.Button).tab_index(0)
                                        .size(24.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                        .flex_row().items_center().justify_center()
                                        .child(kui::glyph_icon(ui, kui::Glyph.Up, 13.0, p.secondary))
                                )
                                .child(
                                    kui_ui::div(ui)
                                        .id_u64(dn_id).role(kgpui::Role.Button).tab_index(0)
                                        .size(24.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                        .flex_row().items_center().justify_center()
                                        .child(kui::glyph_icon(ui, kui::Glyph.Down, 13.0, p.secondary))
                                )
                        )
                );
            }
        }

        let dropdown = kui_ui::div(ui)
            .w_full()
            .p(8.0)
            .gap(6.0)
            .rounded(r)
            .bg(p.panel)
            .border_1()
            .border_color(p.line)
            .shadow_md()
            .flex_col()
            .child(q_input)
            .child(rows);
        root = root.child(dropdown);
    }

    root = root.child(
        kui_ui::text_el(ui, kui::tr(ui, "Type + to search by calling code", "输入 + 可按国际区号搜索"))
            .text_size(12.0)
            .text_color(p.faint)
    );

    let val = pi.phone_value();
    return root, val;
}

var phone_demos: PhoneInput[24] = [PhoneInput { id_str: "phone-input", .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_phone .= phone_demos[ui.preview_slot];
    let session .= ui.state_of(kui_ui::eid_hash("demo:phone_input:session"));
    if !session.initialized {
        session.initialized = true;
        g_phone = new("phone-input", "Mobile number", "US");
    }
    g_phone.label = kui::tr(ui, "Mobile number", "手机号码");

    let p = kui::paint_get();
    let r = kui::surface_radius();
    let el, val = g_phone.render(ui);
    if ui.events.len > 0 && ui.is_focused(g_phone.edit.id) { g_phone.notice.resize(0); }

    let send_id = kui_ui::eid_hash("phone-send-code");
    if ui.was_clicked(send_id) && val.possible {
        g_phone.notice.resize(0);
        let prefix = kui::tr(ui, "Demo verification", "模拟验证");
        g_phone.notice.append(prefix);
        g_phone.notice.append(": ");
        g_phone.notice.append(val.international);
    }

    var send_btn = kui_ui::div(ui)
        .id_u64(send_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Send code", "发送验证码"))
        .tab_index(if val.possible { 0 } else { -1 })
        .w_full()
        .max_w(380.0)
        .h(32.0)
        .rounded(r)
        .bg(p.bright)
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Send code", "发送验证码"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.inverse)
                .whitespace_nowrap()
        );
    if val.possible {
        send_btn = send_btn.cursor_pointer().focus_ring(p.focus);
    } else {
        send_btn = send_btn.opacity(0.45);
    }

    var wrap = kui_ui::div(ui)
        .w_full().min_h(309.0)
        .flex_col()
        .items_center()
        .justify_start()
        .gap(16.0)
        .child(el)
        .child(send_btn);
    if g_phone.notice.len > 0 {
        wrap = wrap.child(
            kui_ui::text_el(ui, g_phone.notice)
                .text_size(12.0)
                .text_color(p.secondary)
        );
    }
    wrap
}
