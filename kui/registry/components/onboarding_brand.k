// OnboardingBrandScreen — Step 2 of 4 company identity, short-form aliases,
// brand accent swatches, and live Card / Chat / Email assistant preview.
// Faithful pure-K source-to-source port of KUI registry/src/components/onboarding_brand.rs.

namespace kui_onboarding_brand;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;

let LUMEN_MARK_SVG: const u8[:] = "<rect x=\"3\" y=\"3\" width=\"11\" height=\"11\" rx=\"2.6\" fill=\"currentColor\"></rect><path d=\"M16.5 9H18.4C19.8359 9 21 10.1641 21 11.6V18.4C21 19.8359 19.8359 21 18.4 21H11.6C10.1641 21 9 19.8359 9 18.4V16.5H14C15.3807 16.5 16.5 15.3807 16.5 14V9Z\" fill=\"currentColor\"></path>";
let LOGOUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";
let HELP_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></circle><path d=\"M9.5 9.5C9.5 8.11929 10.6193 7 12 7C13.3807 7 14.5 8.11929 14.5 9.5C14.5 10.3569 14.0689 11.1131 13.4117 11.5636C12.7283 12.0319 12 12.6716 12 13.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M12.125 16.75H12M12.25 16.75C12.25 16.8881 12.1381 17 12 17C11.8619 17 11.75 16.8881 11.75 16.75C11.75 16.6119 11.8619 16.5 12 16.5C12.1381 16.5 12.25 16.6119 12.25 16.75Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

let CHART_BAR_PCTS: f32[28] = [
    0.36, 0.45, 0.40, 0.54, 0.49, 0.63, 0.56, 0.47, 0.67, 0.74, 0.65, 0.78, 0.72, 0.58,
    0.67, 0.80, 0.87, 0.78, 0.69, 0.83, 0.92, 0.85, 0.76, 0.89, 0.96, 0.87, 1.00, 0.94,
];

let SWATCH_HEXES: u32[8] = [
    0x0190fe, // 1: Sky
    0x635bff, // 2: Indigo
    0xa651f0, // 3: Violet
    0x1e8a4f, // 4: Emerald
    0xe88b00, // 5: Amber
    0xee3e9e, // 6: Rose
    0x0f766e, // 7: Teal preset
    0xc2410c, // 8: Burnt orange preset
];

enum BrandSpecimenMode {
    Card,
    Chat,
    Email,
}

struct ObwTokens {
    dark: bool,
    bg: kgpui::Hsla,
    ink: kgpui::Hsla,
    muted: kgpui::Hsla,
    faint: kgpui::Hsla,
    line: kgpui::Hsla,
    line_firm: kgpui::Hsla,
    card: kgpui::Hsla,
    sk: kgpui::Hsla,
    side: kgpui::Hsla,
    page: kgpui::Hsla,
    dark_fill: kgpui::Hsla,
    on_dark: kgpui::Hsla,
    blue: kgpui::Hsla,
    purple: kgpui::Hsla,
    pink: kgpui::Hsla,
    red: kgpui::Hsla,
    mark: kgpui::Hsla,
    focus: kgpui::Hsla,
}

fn resolve_tokens(dark: bool) -> ObwTokens {
    let pro = kui::pro_palette();
    if dark {
        return ObwTokens {
            dark: true,
            bg: kui_ui::rgb(0x0f0f10),
            ink: kgpui::hsla(0.0, 0.0, 1.0, 0.92),
            muted: kgpui::hsla(0.0, 0.0, 1.0, 0.60),
            faint: kgpui::hsla(0.0, 0.0, 1.0, 0.42),
            line: kgpui::hsla(0.0, 0.0, 1.0, 0.07),
            line_firm: kgpui::hsla(0.0, 0.0, 1.0, 0.18),
            card: kui_ui::rgb(0x18181a),
            sk: kgpui::hsla(0.0, 0.0, 1.0, 0.06),
            side: kgpui::hsla(0.0, 0.0, 1.0, 0.016),
            page: kui_ui::rgb(0x0e0e10),
            dark_fill: kgpui::hsla(0.0, 0.0, 1.0, 0.92),
            on_dark: kui_ui::rgb(0x111111),
            blue: pro.blue,
            purple: pro.purple,
            pink: pro.pink,
            red: kui_ui::rgb(0xff8a7a),
            mark: kui_ui::rgba(0x4d8dffda),
            focus: pro.focus,
        };
    }
    ObwTokens {
        dark: false,
        bg: kui_ui::rgb(0xffffff),
        ink: kgpui::hsla(0.0, 0.0, 0.0, 0.88),
        muted: kgpui::hsla(0.0, 0.0, 0.0, 0.61),
        faint: kgpui::hsla(0.0, 0.0, 0.0, 0.45),
        line: kgpui::hsla(0.0, 0.0, 0.0, 0.06),
        line_firm: kgpui::hsla(0.0, 0.0, 0.0, 0.14),
        card: kui_ui::rgb(0xffffff),
        sk: kgpui::hsla(0.0, 0.0, 0.0, 0.05),
        side: kgpui::hsla(0.0, 0.0, 0.0, 0.018),
        page: kui_ui::rgb(0xf8f8f8),
        dark_fill: kgpui::hsla(0.0, 0.0, 0.0, 0.88),
        on_dark: kui_ui::rgb(0xfcfcfc),
        blue: pro.blue,
        purple: pro.purple,
        pink: pro.pink,
        red: kui_ui::rgb(0xd93a2b),
        mark: kui_ui::rgba(0x0060e2c7),
        focus: pro.focus,
    }
}

struct State {
    id_str: const u8[:],
    name_count: i64 = 1,       // 0..6 (slot 0 defaults to "Northwind")
    specimen_mode: i64 = 0,    // 0=Card, 1=Chat, 2=Email
    swatch_idx: i64 = 0,       // 0=Monochrome, 1..8=SWATCH_HEXES[idx-1]
    palette_open: bool = false,
    custom_hex_open: bool = false,
    err_kind: i64 = 0,         // 0=none, 1=Already added, 2=Enter company name
    toast_kind: i64 = 0,       // 0=none, 1=continue, 2=back, 3=logout, 4=legal
    toast_ts: f32 = 0.0,
}

fn new(id_name: const u8[:] = "onboarding-brand") -> State {
    State {
        id_str: id_name,
        name_count: 1,
        specimen_mode: 0,
        swatch_idx: 0,
        palette_open: false,
        custom_hex_open: false,
        err_kind: 0,
        toast_kind: 0,
        toast_ts: 0.0,
    }
}

fn swatch_hex_label(idx: i64) -> const u8[:] {
    if idx == 1 { return "#0190FE"; }
    if idx == 2 { return "#635BFF"; }
    if idx == 3 { return "#A651F0"; }
    if idx == 4 { return "#1E8A4F"; }
    if idx == 5 { return "#E88B00"; }
    if idx == 6 { return "#EE3E9E"; }
    if idx == 7 { return "#0F766E"; }
    if idx == 8 { return "#C2410C"; }
    "#171717 · Monochrome"
}

fn trim_name_buf(raw: const u8[:]) -> u8[..80] {
    var out: u8[..80] = [];
    var lo: i64 = 0;
    var hi: i64 = raw.len;
    while lo < hi && (raw[lo] == ' ' || raw[lo] == '\t' || raw[lo] == ',') { lo += 1; }
    while hi > lo && (raw[hi - 1] == ' ' || raw[hi - 1] == '\t' || raw[hi - 1] == ',') { hi -= 1; }
    for i in lo..hi {
        if out.len < 80 { out.push(raw[i]); }
    }
    out
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        let ca = if a[i] >= 'A' && a[i] <= 'Z' { a[i] + 32 } else { a[i] };
        let cb = if b[i] >= 'A' && b[i] <= 'Z' { b[i] + 32 } else { b[i] };
        if ca != cb { return false; }
    }
    true
}

fn initial_char_buf(text: const u8[:]) -> u8[..4] {
    var out: u8[..4] = [];
    for i in 0..text.len {
        let c = text[i];
        if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') {
            out.push(if c >= 'a' && c <= 'z' { c - 32 } else { c });
            return out;
        }
    }
    out.push('N');
    out
}

fn sk_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(4.0).bg(bg)
}

fn sk_sq(ui: kui_ui::Ui&, side: f32, rad: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(side).h(side).flex_none().rounded(rad).bg(bg)
}

fn obw_agent_mark(ui: kui_ui::Ui&, seed: const u8[:], color: kgpui::Hsla) -> kui_ui::El {
    let cells = kui::agent_pixel_cells(seed);
    var grid = kui_ui::div(ui).w(16.0).h(16.0).flex_none().flex_col().items_center().justify_center().gap(1.5);
    for r in 0..3 {
        var row_el = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        for c in 0..3 {
            let on = cells[r * 3 + c];
            row_el = row_el.child(
                kui_ui::div(ui).w(3.0).h(3.0).rounded(0.75).bg(if on { color } else { kgpui::transparent_black() })
            );
        }
        grid = grid.child(row_el);
    }
    grid
}

fn specimen_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Card", "名片"); }
    if idx == 1 { return kui::tr(ui, "Chat", "对话"); }
    kui::tr(ui, "Email", "邮件")
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let pal = resolve_tokens(ui.dark_mode);
    let now_s = kui_ui::now_secs() as f32;
    let is_zh = kui::tr(ui, "en", "zh") == "zh";

    let draft_id = kui_ui::eid_hash(str(st.id_str, "-name-draft"));
    let n0_id = kui_ui::eid_hash(str(st.id_str, "-nm-0"));
    let n1_id = kui_ui::eid_hash(str(st.id_str, "-nm-1"));
    let n2_id = kui_ui::eid_hash(str(st.id_str, "-nm-2"));
    let n3_id = kui_ui::eid_hash(str(st.id_str, "-nm-3"));
    let n4_id = kui_ui::eid_hash(str(st.id_str, "-nm-4"));
    let n5_id = kui_ui::eid_hash(str(st.id_str, "-nm-5"));
    let nm_ids: u64[6] = [n0_id, n1_id, n2_id, n3_id, n4_id, n5_id];

    let v0 = ui.read_text_state(n0_id, "Northwind");
    let v1 = ui.read_text_state(n1_id, "");
    let v2 = ui.read_text_state(n2_id, "");
    let v3 = ui.read_text_state(n3_id, "");
    let v4 = ui.read_text_state(n4_id, "");
    let v5 = ui.read_text_state(n5_id, "");
    let nm_vals: const u8[:][6] = [v0, v1, v2, v3, v4, v5];

    let draft_buf = ui.read_text_state(draft_id, "");
    let ph_str = if st.name_count == 0 { "Northwind" } else { kui::tr(ui, "Add a short form", "添加简称") };
    var ed = kui::editor_new(str(st.id_str, "-ed"), kui::InputMode.InlineSingle, ph_str);
    ed.set_text(draft_buf);
    let ed_ev = ed.handle_input(ui);
    let ed_focused = ui.is_focused(ed.id);

    if ed_ev == kui::EditEvent.Changed {
        let v = ed.text_value();
        if v.len > 0 && v[v.len - 1] == ',' {
            let trimmed = trim_name_buf(v);
            if trimmed.len > 0 {
                var dup = false;
                for ci in 0..st.name_count {
                    if eq_ci(nm_vals[ci], trimmed) { dup = true; }
                }
                if dup {
                    st.err_kind = 1;
                } else if st.name_count < 6 {
                    ui.write_text_state(nm_ids[st.name_count], trimmed);
                    st.name_count += 1;
                    st.err_kind = 0;
                    ui.write_text_state(draft_id, "");
                }
            } else {
                ui.write_text_state(draft_id, "");
            }
        } else {
            st.err_kind = 0;
            ui.write_text_state(draft_id, v);
        }
    } else if ed_ev == kui::EditEvent.Submitted {
        let trimmed = trim_name_buf(ed.text_value());
        if trimmed.len > 0 {
            var dup = false;
            for ci in 0..st.name_count {
                if eq_ci(nm_vals[ci], trimmed) { dup = true; }
            }
            if dup {
                st.err_kind = 1;
            } else if st.name_count < 6 {
                ui.write_text_state(nm_ids[st.name_count], trimmed);
                st.name_count += 1;
                st.err_kind = 0;
                ui.write_text_state(draft_id, "");
            }
        } else if st.name_count == 0 {
            st.err_kind = 2;
        } else {
            st.err_kind = 0;
            st.toast_kind = 1;
            st.toast_ts = now_s;
        }
    }

    // Re-read after edits
    let draft_cur = ui.read_text_state(draft_id, "");
    let c0 = ui.read_text_state(n0_id, "Northwind");
    let c1 = ui.read_text_state(n1_id, "");
    let c2 = ui.read_text_state(n2_id, "");
    let c3 = ui.read_text_state(n3_id, "");
    let c4 = ui.read_text_state(n4_id, "");
    let c5 = ui.read_text_state(n5_id, "");
    let cur_names: const u8[:][6] = [c0, c1, c2, c3, c4, c5];

    let has_brand_color = st.swatch_idx >= 1 && st.swatch_idx <= 8;
    let brand_c = if has_brand_color { kui_ui::rgb(SWATCH_HEXES[st.swatch_idx - 1]) } else { pal.dark_fill };
    let mono_bg = brand_c;
    let mono_fg = if has_brand_color { kui_ui::rgb(0xffffff) } else { pal.on_dark };
    let mark_color = if has_brand_color { brand_c } else { pal.mark };
    let bar_fill = if has_brand_color { brand_c.opacity(if pal.dark { 0.30 } else { 0.22 }) } else { pal.sk };

    let container_w = ui.viewport_w;
    let narrow = container_w < 740.0;
    let compact_side = container_w <= 1060.0;
    let split_ratio: f32 = if container_w < 1040.0 { 0.48 } else { 0.50 };
    let left_pad: f32 = if narrow { 20.0 } else if container_w < 980.0 { 24.0 } else { 40.0 };

    // ---- Top 56px Bar ----
    let back_id = kui_ui::eid_hash(str(st.id_str, "-back"));
    let back_hov = ui.is_hovered(back_id);
    if ui.was_clicked(back_id) { st.toast_kind = 2; st.toast_ts = now_s; }

    let logout_id = kui_ui::eid_hash(str(st.id_str, "-logout"));
    let logout_hov = ui.is_hovered(logout_id);
    if ui.was_clicked(logout_id) { st.toast_kind = 3; st.toast_ts = now_s; }

    var top_right = kui_ui::div(ui).flex_row().items_center().gap(12.0);
    if !narrow {
        top_right = top_right.child(
            kui_ui::div(ui).flex_row().items_center().gap(4.0).whitespace_nowrap()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Logged in as", "当前登录")).text_size(12.0).line_height(16.0).text_color(pal.faint))
                .child(kui_ui::text_el(ui, "alex@northwind.com").text_size(12.0).line_height(16.0).text_color(pal.muted))
        );
    }
    top_right = top_right.child(
        kui_ui::div(ui)
            .id_u64(logout_id).h(28.0).pl(8.0).pr(10.0).rounded(6.0)
            .bg(pal.card).border_1().border_color(if logout_hov { pal.line_firm } else { pal.line })
            .cursor_pointer().flex_row().items_center().gap(6.0).whitespace_nowrap()
            .child(kui::pro_svg(ui, LOGOUT_SVG, 14.0, 24.0, pal.faint))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Log out", "退出登录")).text_size(13.0).font_medium().text_color(pal.ink))
    );

    let top_bar = kui_ui::div(ui)
        .w_full().h(56.0).flex_none().pl(if narrow { 16.0 } else { 24.0 }).pr(if narrow { 16.0 } else { 20.0 })
        .flex_row().items_center().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(12.0)
                .child(kui::pro_svg(ui, LUMEN_MARK_SVG, 20.0, 24.0, pal.dark_fill))
                .child(
                    kui_ui::div(ui)
                        .id_u64(back_id).h(28.0).pl(8.0).pr(10.0).rounded(6.0)
                        .bg(pal.card).border_1().border_color(if back_hov { pal.line_firm } else { pal.line })
                        .cursor_pointer().flex_row().items_center().gap(6.0).whitespace_nowrap()
                        .child(kui::pro_icon(ui, kui::ProIcon.ArrowLeft, 14.0, pal.faint))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Back", "返回")).text_size(13.0).font_medium().text_color(pal.ink))
                )
        )
        .child(top_right);

    // ---- Bottom 48px Footer ----
    let terms_id = kui_ui::eid_hash(str(st.id_str, "-terms"));
    let priv_id = kui_ui::eid_hash(str(st.id_str, "-privacy"));
    let t_hov = ui.is_hovered(terms_id);
    let p_hov = ui.is_hovered(priv_id);
    if ui.was_clicked(terms_id) || ui.was_clicked(priv_id) { st.toast_kind = 4; st.toast_ts = now_s; }

    let footer = kui_ui::div(ui)
        .w_full().h(48.0).flex_none().px_pad(if narrow { 20.0 } else { 24.0 })
        .flex_row().items_center().gap(16.0).whitespace_nowrap()
        .child(kui_ui::text_el(ui, "© 2026 Lumen").text_size(12.0).line_height(16.0).text_color(pal.faint))
        .child(kui_ui::div(ui).id_u64(terms_id).cursor_pointer().child(kui_ui::text_el(ui, kui::tr(ui, "Terms", "条款")).text_size(12.0).text_color(if t_hov { pal.muted } else { pal.faint })))
        .child(kui_ui::div(ui).id_u64(priv_id).cursor_pointer().child(kui_ui::text_el(ui, kui::tr(ui, "Privacy", "隐私")).text_size(12.0).text_color(if p_hov { pal.muted } else { pal.faint })));

    // ---- Left Step Body ----
    let trimmed_draft = trim_name_buf(draft_cur);
    let add_disabled = trimmed_draft.len == 0;
    let go_disabled = st.name_count == 0 && add_disabled;

    let add_btn_id = kui_ui::eid_hash(str(st.id_str, "-add-name"));
    let add_hov = ui.is_hovered(add_btn_id);
    if ui.was_clicked(add_btn_id) && !add_disabled {
        var dup = false;
        for ci in 0..st.name_count {
            if eq_ci(cur_names[ci], trimmed_draft) { dup = true; }
        }
        if dup {
            st.err_kind = 1;
        } else if st.name_count < 6 {
            ui.write_text_state(nm_ids[st.name_count], trimmed_draft);
            st.name_count += 1;
            st.err_kind = 0;
            ui.write_text_state(draft_id, "");
        }
    }

    let go_btn_id = kui_ui::eid_hash(str(st.id_str, "-continue"));
    let go_hov = ui.is_hovered(go_btn_id);
    if ui.was_clicked(go_btn_id) && !go_disabled {
        if !add_disabled {
            var dup = false;
            for ci in 0..st.name_count {
                if eq_ci(cur_names[ci], trimmed_draft) { dup = true; }
            }
            if !dup && st.name_count < 6 {
                ui.write_text_state(nm_ids[st.name_count], trimmed_draft);
                st.name_count += 1;
            }
            ui.write_text_state(draft_id, "");
        }
        st.err_kind = 0;
        st.toast_kind = 1;
        st.toast_ts = now_s;
    }

    // Progress dashes (Step 2 of 4)
    var steps_bar = kui_ui::div(ui).mb(20.0).flex_row().items_center().gap(4.0);
    for di in 0..4 {
        steps_bar = steps_bar.child(
            kui_ui::div(ui).w(16.0).h(3.0).rounded(2.0).bg(if di < 2 { pal.dark_fill } else { pal.line })
        );
    }

    let ed_empty = draft_cur.len == 0;
    var ed_box = kui_ui::div(ui)
        .id_u64(ed.id).role(kgpui::Role.TextInput).tab_index(0)
        .flex_1().min_w_0().h_full().cursor_text()
        .flex_row().items_center().overflow_hidden()
        .child(kui_ui::text_el(ui, if ed_empty { ph_str } else { draft_cur }).text_size(13.0).text_color(if ed_empty { pal.faint } else { pal.ink }).whitespace_nowrap());
    if ed_focused {
        ed_box = ed_box.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).flex_none().bg(pal.ink));
    }

    let add_btn = kui_ui::div(ui)
        .id_u64(add_btn_id).w(28.0).h(28.0).flex_none().rounded(8.0)
        .bg(pal.card).border_1().border_color(if !add_disabled && add_hov { pal.line_firm } else { pal.line })
        .opacity(if add_disabled { 0.45 } else { 1.0 })
        .cursor_pointer().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, pal.ink));

    let go_btn = kui_ui::div(ui)
        .id_u64(go_btn_id).w(28.0).h(28.0).flex_none().rounded(8.0)
        .bg(mono_bg)
        .opacity(if go_disabled { 0.45 } else if go_hov { 0.88 } else { 1.0 })
        .cursor_pointer().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 14.0, mono_fg));

    let glow_a: f32 = (if pal.dark { 0.20 } else { 0.24 }) * (if ed_focused { 1.3 } else { 1.0 });
    let box_border = if st.err_kind != 0 { pal.red.opacity(0.55) } else if ed_focused { pal.line_firm } else { pal.line };

    let input_wrap = kui_ui::div(ui)
        .relative().w_full()
        .child(kui_ui::div(ui).absolute().left(-16.0).top(-18.0).child(kui_ui::radial_glow_el(ui, 180.0, 82.0, pal.blue.opacity(glow_a))))
        .child(kui_ui::div(ui).absolute().left(110.0).top(-20.0).child(kui_ui::radial_glow_el(ui, 180.0, 86.0, pal.purple.opacity(glow_a))))
        .child(kui_ui::div(ui).absolute().right(-16.0).top(-18.0).child(kui_ui::radial_glow_el(ui, 170.0, 82.0, pal.pink.opacity(glow_a))))
        .child(
            kui_ui::div(ui)
                .relative().w_full().h(44.0).pl(14.0).pr(8.0).rounded(12.0)
                .bg(pal.card).border_1().border_color(box_border)
                .flex_row().items_center().gap(6.0)
                .child(ed_box)
                .child(add_btn)
                .child(go_btn)
        );

    // Name chips row
    var chips_row = kui_ui::div(ui)
        .w_full().mt(10.0).min_h(26.0)
        .flex_row().flex_wrap().justify_center().items_center().gap(6.0);
    var rm_idx: i64 = -1;
    for ci in 0..st.name_count {
        let rm_id = kui_ui::eid_hash(str(st.id_str, "-rm-chip-", ci));
        let rm_hov = ui.is_hovered(rm_id);
        if ui.was_clicked(rm_id) { rm_idx = ci; }
        chips_row = chips_row.child(
            kui_ui::div(ui)
                .h(26.0).pl(9.0).pr(4.0).rounded(7.0)
                .bg(pal.card).border_1().border_color(pal.line)
                .flex_row().items_center().gap(6.0).whitespace_nowrap()
                .child(kui_ui::text_el(ui, cur_names[ci]).text_size(13.0).font_medium().text_color(pal.ink))
                .child(
                    kui_ui::div(ui).id_u64(rm_id).w(18.0).h(18.0).rounded(4.0)
                        .bg(if rm_hov { pal.line } else { kgpui::transparent_black() })
                        .cursor_pointer().flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, if rm_hov { pal.ink } else { pal.faint }))
                )
        );
    }
    if rm_idx >= 0 && rm_idx < st.name_count {
        for sh in rm_idx..(st.name_count - 1) {
            ui.write_text_state(nm_ids[sh], cur_names[sh + 1]);
        }
        st.name_count -= 1;
        ui.write_text_state(nm_ids[st.name_count], "");
        st.err_kind = 0;
    }

    // Quick alias suggestion chips (`NW`, `Northwind Co.`) when user hasn't added them yet
    let alias_sugs: const u8[:][2] = ["NW", "Northwind Co."];
    for si in 0..2 {
        var exists = false;
        for ci in 0..st.name_count {
            if eq_ci(cur_names[ci], alias_sugs[si]) { exists = true; }
        }
        if !exists && st.name_count < 4 {
            let sid_chip = kui_ui::eid_hash(str(st.id_str, "-sug-al-", si));
            let s_hov = ui.is_hovered(sid_chip);
            if ui.was_clicked(sid_chip) {
                ui.write_text_state(nm_ids[st.name_count], alias_sugs[si]);
                st.name_count += 1;
                st.err_kind = 0;
            }
            chips_row = chips_row.child(
                kui_ui::div(ui).id_u64(sid_chip).h(24.0).px_pad(8.0).rounded(7.0)
                    .bg(if s_hov { pal.sk } else { pal.side }).border_1().border_color(if s_hov { pal.line_firm } else { pal.line })
                    .cursor_pointer().flex_row().items_center().gap(4.0).whitespace_nowrap()
                    .child(kui::pro_icon(ui, kui::ProIcon.Plus, 10.0, pal.faint))
                    .child(kui_ui::text_el(ui, alias_sugs[si]).text_size(11.5).text_color(if s_hov { pal.ink } else { pal.muted }))
            );
        }
    }

    // Mode segmented strip (`Card / Chat / Email`) + Accent disclosure toggle
    var mode_strip = kui_ui::div(ui).p(2.0).rounded(8.0).bg(pal.line).flex_row().items_center().gap(2.0);
    for mi in 0..3 {
        let mid = kui_ui::eid_hash(str(st.id_str, "-mode-", mi));
        let checked = st.specimen_mode == mi;
        let hov = ui.is_hovered(mid);
        if ui.was_clicked(mid) { st.specimen_mode = mi; }
        var tab = kui_ui::div(ui)
            .id_u64(mid).h(24.0).px_pad(9.0).rounded(6.0)
            .cursor_pointer().flex_row().items_center().justify_center().whitespace_nowrap()
            .child(kui_ui::text_el(ui, specimen_label(ui, mi)).text_size(12.0).font_medium().text_color(if checked || hov { pal.ink } else { pal.muted }));
        if checked {
            tab = tab.bg(pal.card).border_1().border_color(pal.line);
        }
        mode_strip = mode_strip.child(tab);
    }

    let kit_id = kui_ui::eid_hash(str(st.id_str, "-brand-kit-toggle"));
    let kit_hov = ui.is_hovered(kit_id);
    if ui.was_clicked(kit_id) {
        st.palette_open = !st.palette_open;
        if !st.palette_open { st.custom_hex_open = false; }
    }
    let kit_toggle = kui_ui::div(ui)
        .id_u64(kit_id).h(28.0).px_pad(9.0).rounded(8.0)
        .bg(pal.card).border_1().border_color(if st.palette_open || kit_hov { pal.line_firm } else { pal.line })
        .cursor_pointer().flex_row().items_center().gap(6.0).whitespace_nowrap()
        .child(kui_ui::div(ui).w(10.0).h(10.0).rounded_full().bg(mono_bg))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Accent", "品牌色")).text_size(12.0).font_medium().text_color(pal.ink))
        .child(kui::pro_icon(ui, if st.palette_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, pal.faint));

    let kit_bar = kui_ui::div(ui).mt(12.0).flex_row().items_center().justify_center().gap(8.0)
        .child(mode_strip)
        .child(kit_toggle);

    var form_col = kui_ui::div(ui).w_full().mt(24.0).flex_col().items_center()
        .child(input_wrap)
        .child(chips_row)
        .child(kit_bar);

    if st.palette_open {
        let def_id = kui_ui::eid_hash(str(st.id_str, "-swatch-default"));
        if ui.was_clicked(def_id) { st.swatch_idx = 0; }
        var swatch_row = kui_ui::div(ui).mt(10.0).flex_row().items_center().justify_center().gap(6.0)
            .child(
                kui_ui::div(ui).id_u64(def_id).w(18.0).h(18.0).rounded_full().bg(pal.dark_fill)
                    .border_2().border_color(if st.swatch_idx == 0 { pal.focus } else { kgpui::transparent_black() })
                    .cursor_pointer()
            );
        for sw_i in 0..6 {
            let sid = kui_ui::eid_hash(str(st.id_str, "-swatch-", sw_i));
            let active_sw = st.swatch_idx == (sw_i + 1);
            if ui.was_clicked(sid) { st.swatch_idx = sw_i + 1; }
            swatch_row = swatch_row.child(
                kui_ui::div(ui).id_u64(sid).w(18.0).h(18.0).rounded_full().bg(kui_ui::rgb(SWATCH_HEXES[sw_i]))
                    .border_2().border_color(if active_sw { pal.focus } else { kgpui::transparent_black() })
                    .cursor_pointer()
            );
        }
        let hex_btn_id = kui_ui::eid_hash(str(st.id_str, "-swatch-hex-btn"));
        let hex_hov = ui.is_hovered(hex_btn_id);
        if ui.was_clicked(hex_btn_id) { st.custom_hex_open = !st.custom_hex_open; }
        swatch_row = swatch_row.child(
            kui_ui::div(ui).id_u64(hex_btn_id).ml(2.0).h(20.0).px_pad(6.0).rounded(5.0)
                .bg(if st.custom_hex_open { pal.line } else { pal.card })
                .border_1().border_color(if hex_hov { pal.line_firm } else { pal.line })
                .cursor_pointer().flex_row().items_center().whitespace_nowrap()
                .child(kui_ui::text_el(ui, "#Hex").text_size(11.0).font_medium().text_color(pal.muted))
        );
        form_col = form_col.child(swatch_row);

        if st.custom_hex_open {
            let p7_id = kui_ui::eid_hash(str(st.id_str, "-preset-teal"));
            let p8_id = kui_ui::eid_hash(str(st.id_str, "-preset-rust"));
            if ui.was_clicked(p7_id) { st.swatch_idx = 7; }
            if ui.was_clicked(p8_id) { st.swatch_idx = 8; }
            form_col = form_col.child(
                kui_ui::div(ui).w_full().mt(8.0).px_pad(10.0).py_pad(7.0).rounded(8.0)
                    .bg(pal.card).border_1().border_color(pal.line)
                    .flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0).whitespace_nowrap()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Token", "色值")).text_size(11.5).text_color(pal.muted))
                            .child(
                                kui_ui::div(ui).px_pad(6.0).py_pad(1.0).rounded(4.0).bg(pal.line)
                                    .child(kui_ui::text_el(ui, swatch_hex_label(st.swatch_idx)).text_size(11.5).font_mono().text_color(pal.ink))
                            )
                    )
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(4.0)
                            .child(
                                kui_ui::div(ui).id_u64(p7_id).h(20.0).px_pad(6.0).rounded(5.0)
                                    .border_1().border_color(if st.swatch_idx == 7 { pal.focus } else { pal.line })
                                    .cursor_pointer().flex_row().items_center().gap(4.0).whitespace_nowrap()
                                    .child(kui_ui::div(ui).w(8.0).h(8.0).rounded_full().bg(kui_ui::rgb(0x0f766e)))
                                    .child(kui_ui::text_el(ui, "#0F766E").text_size(11.0).text_color(pal.muted))
                            )
                            .child(
                                kui_ui::div(ui).id_u64(p8_id).h(20.0).px_pad(6.0).rounded(5.0)
                                    .border_1().border_color(if st.swatch_idx == 8 { pal.focus } else { pal.line })
                                    .cursor_pointer().flex_row().items_center().gap(4.0).whitespace_nowrap()
                                    .child(kui_ui::div(ui).w(8.0).h(8.0).rounded_full().bg(kui_ui::rgb(0xc2410c)))
                                    .child(kui_ui::text_el(ui, "#C2410C").text_size(11.0).text_color(pal.muted))
                            )
                    )
            );
        }
    }

    // Status / error hint
    if st.err_kind == 1 {
        form_col = form_col.child(kui_ui::div(ui).mt(10.0).child(kui_ui::text_el(ui, kui::tr(ui, "Already added", "已添加该名称")).text_size(12.0).text_color(pal.red)));
    } else if st.err_kind == 2 {
        form_col = form_col.child(kui_ui::div(ui).mt(10.0).child(kui_ui::text_el(ui, kui::tr(ui, "Enter your company name to continue.", "请输入公司名称以继续。")).text_size(12.0).text_color(pal.red)));
    } else if st.name_count >= 2 {
        form_col = form_col.child(
            kui_ui::div(ui).mt(10.0).child(
                kui_ui::text_el(ui, str(st.name_count, " ", kui::tr(ui, "names", "个名称"), " · ", cur_names[0])).text_size(12.0).text_color(pal.faint)
            )
        );
    }

    let left_w: f32 = if narrow { container_w } else { container_w * split_ratio };
    let left_main = kui_ui::div(ui)
        .w(left_w).flex_1().min_h(0.0).px_pad(left_pad).py_pad(16.0)
        .flex_col().items_center().justify_center()
        .child(
            kui_ui::div(ui).w_full().max_w(440.0).flex_col().items_center()
                .child(steps_bar)
                .child(kui_ui::text_el(ui, kui::tr(ui, "What's your company called?", "你的公司叫什么名字？")).text_size(24.0).line_height(32.0).font_medium().text_color(pal.ink).text_center())
                .child(
                    kui_ui::div(ui).mt(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Your assistant introduces itself with it. Add short forms, too.", "助手会用这个名字展示名称，也可以添加常用简称。")).text_size(13.0).line_height(20.0).text_color(pal.muted).text_center())
                )
                .child(form_col)
        );

    var root = kui_ui::div(ui).w_full().h_full().relative().bg(pal.bg).overflow_hidden().flex_col();

    // ---- Right Decorative Live Brand Dashboard Preview ----
    if !narrow {
        let primary_name: const u8[:] = if st.name_count > 0 { cur_names[0] } else if trimmed_draft.len > 0 { trimmed_draft } else { "Northwind" };
        let has_primary = st.name_count > 0 || trimmed_draft.len > 0;
        let init_buf = initial_char_buf(primary_name);
        let alias_ref: const u8[:] = if st.name_count > 1 { cur_names[1] } else { primary_name };

        // Sidebar
        var ws_row = kui_ui::div(ui).h(32.0).px_pad(if compact_side { 0.0 } else { 8.0 }).rounded(8.0).flex_row().items_center().gap(8.0);
        if compact_side { ws_row = ws_row.justify_center(); }
        if has_primary {
            ws_row = ws_row.child(
                kui_ui::div(ui).w(16.0).h(16.0).flex_none().rounded(4.0).bg(mono_bg)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, init_buf).text_size(10.0).font_medium().text_color(mono_fg))
            );
            if !compact_side {
                ws_row = ws_row
                    .child(kui_ui::text_el(ui, primary_name).text_size(13.0).font_medium().text_color(pal.ink).truncate())
                    .child(kui_ui::div(ui).w(4.0).h(4.0).flex_none().rounded_full().bg(pal.faint.opacity(0.6)));
            }
        } else {
            ws_row = ws_row.child(sk_sq(ui, 16.0, 4.0, pal.sk));
            if !compact_side { ws_row = ws_row.child(sk_bar(ui, 64.0, 8.0, pal.sk)); }
        }

        var side = kui_ui::div(ui)
            .w(if compact_side { 52.0 } else { 176.0 }).flex_none()
            .py_pad(10.0).px_pad(if compact_side { 8.0 } else { 12.0 })
            .flex_col().gap(18.0).child(ws_row);

        let nav_ws: f32[8] = [75.0, 67.0, 59.0, 75.0, 80.0, 72.0, 56.0, 64.0];
        for gi in 0..4 {
            var grp = kui_ui::div(ui).px_pad(if compact_side { 0.0 } else { 4.0 }).flex_col().gap(10.0);
            if compact_side { grp = grp.items_center(); }
            if !compact_side { grp = grp.child(sk_bar(ui, 30.0, 6.0, pal.sk)); }
            for k in 0..2 {
                var row = kui_ui::div(ui).flex_row().items_center().gap(10.0).child(sk_sq(ui, 10.0, 3.0, pal.sk));
                if !compact_side { row = row.child(sk_bar(ui, nav_ws[gi * 2 + k], 8.0, pal.sk)); }
                grp = grp.child(row);
            }
            side = side.child(grp);
        }

        // Alias row (`Also answers to`)
        let tag_bg = if has_brand_color { brand_c.opacity(0.12) } else { pal.blue.opacity(0.10) };
        let tag_fg = if has_brand_color { brand_c } else { pal.blue };
        var aka_row = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(6.0);
        if st.name_count > 1 {
            aka_row = aka_row.child(kui_ui::text_el(ui, kui::tr(ui, "Also answers to", "同时响应简称")).text_size(11.5).text_color(pal.faint));
            let shown_al = if st.name_count - 1 < 3 { st.name_count - 1 } else { 3 };
            for ai in 0..shown_al {
                aka_row = aka_row.child(
                    kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(tag_bg).flex_row().items_center().whitespace_nowrap()
                        .child(kui_ui::text_el(ui, cur_names[ai + 1]).text_size(11.0).font_medium().text_color(tag_fg))
                );
            }
        } else {
            aka_row = aka_row.child(sk_bar(ui, 88.0, 8.0, pal.sk)).child(kui_ui::div(ui).w(56.0).h(16.0).rounded(5.0).bg(pal.sk));
        }

        // Specimen card (Card / Chat / Email)
        var specimen_card = kui_ui::div(ui).w_full().min_h(156.0).p(14.0).rounded(10.0).border_1().border_color(pal.line).flex_col();
        if st.specimen_mode == 0 {
            specimen_card = specimen_card.gap(12.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(10.0)
                        .child(obw_agent_mark(ui, primary_name, mark_color))
                        .child(kui_ui::text_el(ui, str(primary_name, " ", kui::tr(ui, "Assistant", "助手"))).text_size(13.0).font_medium().text_color(pal.ink).truncate())
                        .child(
                            kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(pal.line).flex_row().items_center().whitespace_nowrap()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Draft", "草稿")).text_size(11.0).font_medium().text_color(pal.muted))
                        )
                )
                .child(
                    kui_ui::div(ui).px_pad(13.0).py_pad(9.0)
                        .rounded_tl(4.0).rounded_tr(12.0).rounded_br(12.0).rounded_bl(12.0)
                        .bg(pal.side).border_1().border_color(pal.line)
                        .child(kui_ui::text_el(ui, str("Hi, I'm the ", primary_name, " assistant – ask me anything about our products, plans or your account.")).text_size(12.5).line_height(19.0).text_color(pal.ink))
                )
                .child(aka_row);
        } else if st.specimen_mode == 1 {
            let q_el = if is_zh {
                kui_ui::text_el(ui, str(alias_ref, " 包含团队单点登录 SSO 吗？")).text_size(12.0).text_color(mono_fg)
            } else {
                kui_ui::text_el(ui, str("Does ", alias_ref, " include team SSO?")).text_size(12.0).text_color(mono_fg)
            };
            let a_el = if is_zh {
                kui_ui::text_el(ui, str(primary_name, " 商业版默认内置 SAML SSO 与 SCIM 目录同步。")).text_size(12.0).line_height(17.0).text_color(pal.ink)
            } else {
                kui_ui::text_el(ui, str("Yes — ", primary_name, " Business includes SAML SSO and SCIM out of the box.")).text_size(12.0).line_height(17.0).text_color(pal.ink)
            };
            specimen_card = specimen_card.justify_between().gap(10.0)
                .child(
                    kui_ui::div(ui).w_full().flex_row().justify_end()
                        .child(
                            kui_ui::div(ui).px_pad(11.0).py_pad(7.0)
                                .rounded_tl(12.0).rounded_tr(4.0).rounded_bl(12.0).rounded_br(12.0)
                                .bg(mono_bg).child(q_el)
                        )
                )
                .child(
                    kui_ui::div(ui).flex_row().items_start().gap(10.0)
                        .child(kui_ui::div(ui).mt(4.0).child(obw_agent_mark(ui, primary_name, mark_color)))
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().px_pad(12.0).py_pad(8.0)
                                .rounded_tl(4.0).rounded_tr(12.0).rounded_br(12.0).rounded_bl(12.0)
                                .bg(pal.side).border_1().border_color(pal.line).child(a_el)
                        )
                )
                .child(aka_row);
        } else {
            let body_el = if is_zh {
                kui_ui::text_el(ui, str("以下是来自 ", primary_name, " 助手的会话摘要，并附带 northwind.com 参考链接。")).text_size(12.0).line_height(18.0).text_color(pal.ink)
            } else {
                kui_ui::text_el(ui, str("Here is a summary from the ", primary_name, " assistant, plus links from northwind.com.")).text_size(12.0).line_height(18.0).text_color(pal.ink)
            };
            specimen_card = specimen_card.justify_between().gap(10.0)
                .child(
                    kui_ui::div(ui).pb(8.0).border_b_1().border_color(pal.line).flex_row().items_center().gap(9.0)
                        .child(
                            kui_ui::div(ui).w(22.0).h(22.0).rounded(6.0).bg(mono_bg)
                                .flex_row().items_center().justify_center()
                                .child(kui_ui::text_el(ui, init_buf).text_size(11.0).font_semibold().text_color(mono_fg))
                        )
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_col()
                                .child(kui_ui::text_el(ui, str(primary_name, " Support")).text_size(12.5).font_medium().text_color(pal.ink).truncate())
                                .child(kui_ui::text_el(ui, "support@northwind.com").text_size(11.0).text_color(pal.faint))
                        )
                )
                .child(body_el)
                .child(aka_row);
        }

        // Preview interactive tabs
        var pv_tabs = kui_ui::div(ui)
            .w_full().px_pad(14.0).py_pad(8.0).border_b_1().border_color(pal.line)
            .flex_row().items_center().gap(6.0).overflow_hidden();
        for mi in 0..3 {
            let ptid = kui_ui::eid_hash(str(st.id_str, "-pv-tab-", mi));
            let on = st.specimen_mode == mi;
            if ui.was_clicked(ptid) { st.specimen_mode = mi; }
            pv_tabs = pv_tabs.child(
                kui_ui::div(ui)
                    .id_u64(ptid).h(26.0).pl(8.0).pr(10.0).rounded(7.0)
                    .bg(if on { pal.side } else { kgpui::transparent_black() })
                    .border_1().border_color(if on { pal.line_firm } else { pal.line })
                    .cursor_pointer().flex_row().items_center().gap(6.0).whitespace_nowrap()
                    .child(kui_ui::div(ui).w(7.0).h(7.0).rounded_full().bg(if on { mono_bg } else { pal.sk }))
                    .child(kui_ui::text_el(ui, specimen_label(ui, mi)).text_size(11.5).text_color(if on { pal.ink } else { pal.muted }))
            );
        }

        // Conversations 28-bar chart tinted with brand accent
        var plot_bars = kui_ui::div(ui).flex_1().min_w_0().h(108.0).flex_row().items_end().gap(4.0);
        for bi in 0..28 {
            plot_bars = plot_bars.child(
                kui_ui::div(ui).flex_1().min_w_0().h(CHART_BAR_PCTS[bi] * 102.0).rounded_tl(3.0).rounded_tr(3.0).bg(bar_fill)
            );
        }
        let chart_card = kui_ui::div(ui)
            .w_full().rounded(10.0).border_1().border_color(pal.line).overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui).h(30.0).px_pad(12.0).border_b_1().border_color(pal.line).flex_row().items_center().gap(8.0)
                    .child(sk_sq(ui, 9.0, 3.0, pal.sk))
                    .child(sk_bar(ui, 76.0, 7.0, pal.sk))
            )
            .child(kui_ui::div(ui).p(12.0).child(plot_bars));

        // Knowledge row (`northwind.com · Learning`)
        let know_card = kui_ui::div(ui)
            .w_full().rounded(10.0).border_1().border_color(pal.line).overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui).h(34.0).px_pad(12.0).flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(8.0)
                            .child(
                                kui_ui::div(ui).w(15.0).h(15.0).rounded(4.0).bg(mono_bg)
                                    .flex_row().items_center().justify_center()
                                    .child(kui_ui::text_el(ui, init_buf).text_size(9.0).font_medium().text_color(mono_fg))
                            )
                            .child(kui_ui::text_el(ui, "northwind.com").text_size(12.5).font_medium().text_color(pal.ink))
                    )
                    .child(
                        kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(pal.blue.opacity(0.10)).flex_row().items_center().whitespace_nowrap()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Learning", "学习中")).text_size(11.0).font_medium().text_color(pal.blue))
                    )
            );

        let body_top = kui_ui::div(ui)
            .w_full().h(42.0).flex_none().px_pad(14.0).border_b_1().border_color(pal.line)
            .flex_row().items_center().justify_between()
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(10.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 14.0, pal.faint))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Overview", "概览")).text_size(12.5).font_medium().text_color(pal.muted))
            )
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(kui_ui::div(ui).w(24.0).h(24.0).rounded(6.0).bg(pal.side).border_1().border_color(pal.line).flex_row().items_center().justify_center().child(kui::pro_icon(ui, kui::ProIcon.Thread, 13.0, pal.faint)))
                    .child(kui_ui::div(ui).w(24.0).h(24.0).rounded(6.0).bg(pal.side).border_1().border_color(pal.line).flex_row().items_center().justify_center().child(kui::pro_svg(ui, HELP_CIRCLE_SVG, 13.0, 24.0, pal.faint)))
            );

        let body = kui_ui::div(ui)
            .flex_1().min_w_0().mt(8.0).mb(8.0).rounded_tl(10.0).rounded_bl(10.0)
            .bg(pal.card).border_1().border_color(pal.line).flex_col().overflow_hidden()
            .child(body_top)
            .child(pv_tabs)
            .child(
                kui_ui::div(ui).w_full().px_pad(14.0).pt(14.0).pb(24.0).flex_col().gap(18.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_col().gap(8.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Your assistant", "你的助手")).text_size(13.5).font_medium().text_color(pal.ink))
                            .child(specimen_card)
                    )
                    .child(
                        kui_ui::div(ui).w_full().flex_col().gap(8.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Conversations", "对话量")).text_size(13.5).font_medium().text_color(pal.ink))
                            .child(chart_card)
                    )
                    .child(
                        kui_ui::div(ui).w_full().flex_col().gap(8.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Knowledge", "知识库")).text_size(13.5).font_medium().text_color(pal.ink))
                            .child(know_card)
                    )
            );

        let win = kui_ui::div(ui)
            .w_full().rounded_tl(12.0).bg(pal.page).border_t_1().border_l_1().border_color(pal.line)
            .overflow_hidden().flex_row().child(side).child(body);

        root = root.child(
            kui_ui::div(ui)
                .absolute().top(56.0).bottom(0.0).left(container_w * split_ratio).right(0.0)
                .pt(12.0).pl(8.0).overflow_hidden()
                .child(win)
                .child(kui_ui::div(ui).absolute().top(0.0).left(0.0).right(0.0).h(22.0).bg_gradient(pal.bg, pal.bg.opacity(0.0), 1.5707963))
                .child(kui_ui::div(ui).absolute().bottom(0.0).left(0.0).right(0.0).h(72.0).bg_gradient(pal.bg.opacity(0.0), pal.bg, 1.5707963))
        );
    }

    root = root.child(top_bar).child(left_main).child(footer);

    if st.toast_kind != 0 && (now_s - st.toast_ts) < 2.6 {
        let msg = if st.toast_kind == 1 {
            kui::tr(ui, "Brand identity saved — continuing to tone setup", "品牌信息已保存，正在进入语气设置")
        } else if st.toast_kind == 2 {
            kui::tr(ui, "Returned to website step", "已返回网站设置步骤")
        } else if st.toast_kind == 3 {
            kui::tr(ui, "Signed out of alex@northwind.com", "已退出 alex@northwind.com")
        } else {
            kui::tr(ui, "Lumen legal policies", "Lumen 法律条款")
        };
        root = root.child(
            kui_ui::div(ui).absolute().bottom(18.0).left(24.0)
                .child(kui::pro_toast_banner(ui, msg, pal.blue))
        );
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("onboarding-brand-demo-st");
    var st = new("onboarding-brand-demo");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let p0 = r.int_val;
            st.name_count = p0 & 7;
            st.specimen_mode = (p0 >> 3) & 3;
            st.swatch_idx = (p0 >> 5) & 15;
            st.palette_open = ((p0 >> 9) & 1) != 0;
            st.custom_hex_open = ((p0 >> 10) & 1) != 0;
            st.err_kind = (p0 >> 11) & 3;
            st.toast_kind = (p0 >> 13) & 7;
            st.toast_ts = r.float_val;
        }
    }

    let out = render(st, ui);

    {
        let w .= ui.state_of(sid);
        w.initialized = true;
        w.int_val = (st.name_count & 7)
            | ((st.specimen_mode & 3) << 3)
            | ((st.swatch_idx & 15) << 5)
            | ((if st.palette_open { 1 } else { 0 }) << 9)
            | ((if st.custom_hex_open { 1 } else { 0 }) << 10)
            | ((st.err_kind & 3) << 11)
            | ((st.toast_kind & 7) << 13);
        w.float_val = st.toast_ts;
    }
    out
}
