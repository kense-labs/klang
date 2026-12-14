// OnboardingWebsiteScreen — Split-screen website onboarding step (Step 1 of 4)
// with glowing domain chips and live Knowledge dashboard preview.
// Faithful pure-K source-to-source port of KUI registry/src/components/onboarding_website.rs.

namespace kui_onboarding_website;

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

let LUMEN_MARK_SVG: const u8[:] = "<path d=\"M10.5 2.5H19C20.3807 2.5 21.5 3.61929 21.5 5V13.5C21.5 14.8807 20.3807 16 19 16H16V19C16 20.3807 14.8807 21.5 13.5 21.5H5C3.61929 21.5 2.5 20.3807 2.5 19V10.5C2.5 9.11929 3.61929 8 5 8H8V5C8 3.61929 9.11929 2.5 10.5 2.5ZM9.25 9.25V13.5C9.25 14.1904 9.80964 14.75 10.5 14.75H14.75V10.5C14.75 9.80964 14.1904 9.25 13.5 9.25H9.25Z\" fill=\"currentColor\"></path>";
let LOGOUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";
let HELP_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></circle><path d=\"M9.5 9.5C9.5 8.11929 10.6193 7 12 7C13.3807 7 14.5 8.11929 14.5 9.5C14.5 10.3569 14.0689 11.1131 13.4117 11.5636C12.7283 12.0319 12 12.6716 12 13.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M12.125 16.75H12M12.25 16.75C12.25 16.8881 12.1381 17 12 17C11.8619 17 11.75 16.8881 11.75 16.75C11.75 16.6119 11.8619 16.5 12 16.5C12.1381 16.5 12.25 16.6119 12.25 16.75Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

let CHART_BARS: f32[28] = [
    0.34, 0.43, 0.38, 0.51, 0.46, 0.60, 0.53, 0.45, 0.64, 0.70, 0.62, 0.74, 0.68, 0.55,
    0.64, 0.76, 0.83, 0.74, 0.66, 0.79, 0.87, 0.81, 0.72, 0.85, 0.91, 0.83, 0.95, 0.89,
];

enum OnboardingWebsiteLayout {
    Inset,
    Flat,
}

struct ObwTokens {
    dark: bool,
    bg: kgpui::Hsla,
    page: kgpui::Hsla,
    card: kgpui::Hsla,
    side: kgpui::Hsla,
    sk: kgpui::Hsla,
    line: kgpui::Hsla,
    line_firm: kgpui::Hsla,
    ink: kgpui::Hsla,
    muted: kgpui::Hsla,
    faint: kgpui::Hsla,
    dark_fill: kgpui::Hsla,
    on_dark: kgpui::Hsla,
    blue: kgpui::Hsla,
    purple: kgpui::Hsla,
    pink: kgpui::Hsla,
    red: kgpui::Hsla,
    green: kgpui::Hsla,
    green_ink: kgpui::Hsla,
    green_soft: kgpui::Hsla,
}

fn obw_tokens(dark: bool) -> ObwTokens {
    if dark {
        return ObwTokens {
            dark: true,
            bg: kui_ui::rgb(0x0f0f10),
            page: kui_ui::rgb(0x0e0e10),
            card: kui_ui::rgb(0x18181a),
            side: kgpui::hsla(0.0, 0.0, 1.0, 0.018),
            sk: kgpui::hsla(0.0, 0.0, 1.0, 0.06),
            line: kgpui::hsla(0.0, 0.0, 1.0, 0.07),
            line_firm: kgpui::hsla(0.0, 0.0, 1.0, 0.18),
            ink: kgpui::hsla(0.0, 0.0, 1.0, 0.92),
            muted: kgpui::hsla(0.0, 0.0, 1.0, 0.60),
            faint: kgpui::hsla(0.0, 0.0, 1.0, 0.42),
            dark_fill: kgpui::hsla(0.0, 0.0, 1.0, 0.92),
            on_dark: kui_ui::rgb(0x111111),
            blue: kui_ui::rgb(0x4fb0fe),
            purple: kui_ui::rgb(0xb98af0),
            pink: kui_ui::rgb(0xf06db5),
            red: kui_ui::rgb(0xff8a7a),
            green: kui_ui::rgb(0x5fc88a),
            green_ink: kui_ui::rgb(0x7dcf9f),
            green_soft: kgpui::hsla(145.0 / 360.0, 0.46, 0.65, 0.14),
        };
    }
    ObwTokens {
        dark: false,
        bg: kui_ui::rgb(0xffffff),
        page: kui_ui::rgb(0xf8f8f8),
        card: kui_ui::rgb(0xffffff),
        side: kgpui::hsla(0.0, 0.0, 0.0, 0.018),
        sk: kgpui::hsla(0.0, 0.0, 0.0, 0.05),
        line: kgpui::hsla(0.0, 0.0, 0.0, 0.06),
        line_firm: kgpui::hsla(0.0, 0.0, 0.0, 0.14),
        ink: kgpui::hsla(0.0, 0.0, 0.0, 0.88),
        muted: kgpui::hsla(0.0, 0.0, 0.0, 0.61),
        faint: kgpui::hsla(0.0, 0.0, 0.0, 0.45),
        dark_fill: kgpui::hsla(0.0, 0.0, 0.0, 0.88),
        on_dark: kui_ui::rgb(0xfcfcfc),
        blue: kui_ui::rgb(0x0190fe),
        purple: kui_ui::rgb(0xa651f0),
        pink: kui_ui::rgb(0xee3e9e),
        red: kui_ui::rgb(0xd93a2b),
        green: kui_ui::rgb(0x5fc88a),
        green_ink: kui_ui::rgb(0x1e8a4f),
        green_soft: kgpui::hsla(145.0 / 360.0, 0.48, 0.58, 0.14),
    }
}

struct State {
    id_str: const u8[:],
    domain_count: i64 = 0,       // 0..6 stored in text state slots
    invalid_kind: i64 = 0,       // 0=none, 1=invalid domain, 2=add at least one domain
    crawl_details_open: bool = true,
    is_flat: bool = false,
    toast_kind: i64 = 0,         // 0=none, 1=continue, 2=logout, 3=terms, 4=privacy
    toast_ts: f32 = 0.0,
    last_anim_ts: f32 = 0.0,
}

fn new(id_name: const u8[:] = "onboarding-website") -> State {
    State {
        id_str: id_name,
        domain_count: 0,
        invalid_kind: 0,
        crawl_details_open: true,
        is_flat: false,
        toast_kind: 0,
        toast_ts: 0.0,
        last_anim_ts: 0.0,
    }
}

fn to_lower_ascii(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { return b + 32; }
    b
}

fn to_upper_ascii(b: u8) -> u8 {
    if b >= 'a' && b <= 'z' { return b - 32; }
    b
}

fn is_alnum_ascii(b: u8) -> bool {
    (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9')
}

fn is_alpha_ascii(b: u8) -> bool {
    (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z')
}

fn is_digit_ascii(b: u8) -> bool {
    b >= '0' && b <= '9'
}

fn starts_with_lit(s: const u8[:], prefix: const u8[:]) -> bool {
    if s.len < prefix.len { return false; }
    for i in 0..prefix.len {
        if s[i] != prefix[i] { return false; }
    }
    true
}

fn normalize_domain_buf(raw: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var lo: i64 = 0;
    var hi: i64 = raw.len;
    while lo < hi && (raw[lo] == ' ' || raw[lo] == '\t' || raw[lo] == ',' || raw[lo] == ';') { lo += 1; }
    while hi > lo && (raw[hi - 1] == ' ' || raw[hi - 1] == '\t' || raw[hi - 1] == ',' || raw[hi - 1] == ';') { hi -= 1; }
    if lo >= hi { return out; }

    var lower: u8[..128] = [];
    for i in lo..hi {
        if lower.len < 128 { lower.push(to_lower_ascii(raw[i])); }
    }

    // Strip scheme `://`
    var start: i64 = 0;
    var had_scheme = false;
    var idx: i64 = 0;
    while idx + 2 < lower.len {
        if lower[idx] == ':' && lower[idx + 1] == '/' && lower[idx + 2] == '/' {
            start = idx + 3;
            had_scheme = true;
            break;
        }
        idx += 1;
    }

    // Stop at first `/`, `?`, `#`
    var end = lower.len;
    for i in start..lower.len {
        let c = lower[i];
        if c == '/' || c == '?' || c == '#' {
            end = i;
            break;
        }
    }

    // Strip userinfo `@` when preceded by scheme
    if had_scheme {
        var at_last: i64 = -1;
        for i in start..end {
            if lower[i] == '@' { at_last = i; }
        }
        if at_last >= start { start = at_last + 1; }
    }

    // Strip numeric `:port`
    var colon_last: i64 = -1;
    for i in start..end {
        if lower[i] == ':' { colon_last = i; }
    }
    if colon_last > start && colon_last + 1 < end {
        var all_digits = true;
        for i in (colon_last + 1)..end {
            if !is_digit_ascii(lower[i]) { all_digits = false; }
        }
        if all_digits { end = colon_last; }
    }

    // Strip leading `www.`
    if end - start >= 4 && lower[start] == 'w' && lower[start + 1] == 'w' && lower[start + 2] == 'w' && lower[start + 3] == '.' {
        start += 4;
    }

    // Trim trailing dots
    while end > start && lower[end - 1] == '.' {
        end -= 1;
    }

    for i in start..end {
        if out.len < 128 { out.push(lower[i]); }
    }
    out
}

fn is_valid_domain(dom: const u8[:]) -> bool {
    if dom.len < 3 || dom.len > 128 { return false; }
    var dot_count: i64 = 0;
    var label_len: i64 = 0;
    var last_dot: i64 = -1;
    for i in 0..dom.len {
        let c = dom[i];
        if c == ' ' || c == '@' || c == '/' || c == ':' { return false; }
        if c == '.' {
            if label_len == 0 || label_len > 63 { return false; }
            if dom[i - 1] == '-' { return false; }
            dot_count += 1;
            label_len = 0;
            last_dot = i;
        } else {
            if label_len == 0 && c == '-' { return false; }
            if !is_alnum_ascii(c) && c != '-' { return false; }
            label_len += 1;
        }
    }
    if dot_count < 1 || label_len < 2 || label_len > 63 { return false; }
    if dom[dom.len - 1] == '-' { return false; }
    let tld_start = last_dot + 1;
    for i in tld_start..dom.len {
        if !is_alpha_ascii(dom[i]) { return false; }
    }
    true
}

fn infer_source_kind(ui: kui_ui::Ui&, dom: const u8[:]) -> const u8[:] {
    if starts_with_lit(dom, "docs.") || starts_with_lit(dom, "dev.") || starts_with_lit(dom, "developer.") {
        return kui::tr(ui, "Docs", "文档站");
    }
    if starts_with_lit(dom, "help.") || starts_with_lit(dom, "support.") || starts_with_lit(dom, "kb.") {
        return kui::tr(ui, "Help center", "帮助中心");
    }
    kui::tr(ui, "Website", "官网")
}

fn derive_brand_title_buf(dom: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    if dom.len == 0 {
        out.append("Workspace");
        return out;
    }
    var first_dot: i64 = -1;
    var second_dot: i64 = -1;
    for i in 0..dom.len {
        if dom[i] == '.' {
            if first_dot < 0 { first_dot = i; }
            else if second_dot < 0 { second_dot = i; }
        }
    }
    var lo: i64 = 0;
    var hi: i64 = if first_dot > 0 { first_dot } else { dom.len };
    if second_dot > first_dot && (starts_with_lit(dom, "docs.") || starts_with_lit(dom, "help.") || starts_with_lit(dom, "support.") || starts_with_lit(dom, "dev.") || starts_with_lit(dom, "kb.") || starts_with_lit(dom, "blog.") || starts_with_lit(dom, "app.")) {
        lo = first_dot + 1;
        hi = second_dot;
    }
    if lo < hi {
        out.push(to_upper_ascii(dom[lo]));
        for i in (lo + 1)..hi {
            if out.len < 64 { out.push(dom[i]); }
        }
    } else {
        out.append("Workspace");
    }
    out
}

fn domain_page_estimate(dom: const u8[:]) -> i64 {
    var h: u32 = 19;
    for i in 0..dom.len {
        h = h * 31 + dom[i];
    }
    24 + ((h % 140) as i64)
}

fn monogram_char_buf(text: const u8[:]) -> u8[..4] {
    var out: u8[..4] = [];
    for i in 0..text.len {
        if is_alnum_ascii(text[i]) {
            out.push(to_upper_ascii(text[i]));
            return out;
        }
    }
    out.push('L');
    out
}

fn render_sk_bar(ui: kui_ui::Ui&, t: ObwTokens, w_px: f32, h_px: f32, rad: f32) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(rad).bg(t.sk)
}

fn render_agent_mark(ui: kui_ui::Ui&, seed: const u8[:], color: kgpui::Hsla, full: bool, busy: bool, elapsed_ms: f32, reduced: bool) -> kui_ui::El {
    let cells = kui::agent_pixel_cells(seed);
    var grid = kui_ui::div(ui).w(16.0).h(16.0).flex_none().flex_col().items_center().justify_center().gap(1.5);
    for r in 0..3 {
        var row_el = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        for c in 0..3 {
            let idx = r * 3 + c;
            let on = full || cells[idx];
            let alpha: f32 = if busy && !reduced {
                let phase: f32 = ((elapsed_ms + kui::AGENT_WAVE_MS[idx]) / 1200.0) * 6.2831853;
                let wave: f32 = 0.60 + 0.40 * cos(phase);
                if on { wave } else { 0.16 * wave }
            } else if on {
                1.0
            } else {
                0.0
            };
            row_el = row_el.child(kui_ui::div(ui).w(3.0).h(3.0).rounded(0.75).bg(color.opacity(alpha)));
        }
        grid = grid.child(row_el);
    }
    grid
}

fn render_monogram_tile(ui: kui_ui::Ui&, t: ObwTokens, text: const u8[:], side: f32, font_px: f32) -> kui_ui::El {
    let ch = monogram_char_buf(text);
    kui_ui::div(ui)
        .w(side).h(side).flex_none().rounded(4.0).bg(t.dark_fill)
        .flex_row().items_center().justify_center()
        .child(kui_ui::text_el(ui, ch).text_size(font_px).font_medium().text_color(t.on_dark))
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let t = obw_tokens(ui.dark_mode);
    let reduced = kui::disabled_motion();
    let now_s = kui_ui::now_secs() as f32;
    let elapsed_ms = now_s * 1000.0;
    let is_zh = kui::tr(ui, "en", "zh") == "zh";

    let draft_id = kui_ui::eid_hash(str(st.id_str, "-dom-draft"));
    let d0_id = kui_ui::eid_hash(str(st.id_str, "-dom-0"));
    let d1_id = kui_ui::eid_hash(str(st.id_str, "-dom-1"));
    let d2_id = kui_ui::eid_hash(str(st.id_str, "-dom-2"));
    let d3_id = kui_ui::eid_hash(str(st.id_str, "-dom-3"));
    let d4_id = kui_ui::eid_hash(str(st.id_str, "-dom-4"));
    let d5_id = kui_ui::eid_hash(str(st.id_str, "-dom-5"));
    let dom_ids: u64[6] = [d0_id, d1_id, d2_id, d3_id, d4_id, d5_id];

    let d0_v = ui.read_text_state(d0_id, "");
    let d1_v = ui.read_text_state(d1_id, "");
    let d2_v = ui.read_text_state(d2_id, "");
    let d3_v = ui.read_text_state(d3_id, "");
    let d4_v = ui.read_text_state(d4_id, "");
    let d5_v = ui.read_text_state(d5_id, "");
    let dom_vals: const u8[:][6] = [d0_v, d1_v, d2_v, d3_v, d4_v, d5_v];

    // Live Editor handling
    let draft_buf = ui.read_text_state(draft_id, "");
    var ed = kui::editor_new(str(st.id_str, "-ed"), kui::InputMode.InlineSingle, "northwind.com");
    ed.set_text(draft_buf);
    let ed_ev = ed.handle_input(ui);
    let ed_focused = ui.is_focused(ed.id);

    if ed_ev == kui::EditEvent.Changed {
        let v = ed.text_value();
        if v.len > 0 && (v[v.len - 1] == ',' || v[v.len - 1] == ' ') {
            let norm = normalize_domain_buf(v);
            if is_valid_domain(norm) {
                var dup = false;
                for ci in 0..st.domain_count {
                    if dom_vals[ci] == norm { dup = true; }
                }
                if !dup && st.domain_count < 6 {
                    ui.write_text_state(dom_ids[st.domain_count], norm);
                    st.domain_count += 1;
                    st.last_anim_ts = now_s;
                }
                st.invalid_kind = 0;
                ui.write_text_state(draft_id, "");
            } else {
                st.invalid_kind = 1;
                ui.write_text_state(draft_id, v);
            }
        } else {
            st.invalid_kind = 0;
            ui.write_text_state(draft_id, v);
        }
    } else if ed_ev == kui::EditEvent.Submitted {
        let v = ed.text_value();
        if v.len == 0 {
            if st.domain_count == 0 {
                st.invalid_kind = 2;
            } else {
                st.invalid_kind = 0;
                st.toast_kind = 1;
                st.toast_ts = now_s;
            }
        } else {
            let norm = normalize_domain_buf(v);
            if is_valid_domain(norm) {
                var dup = false;
                for ci in 0..st.domain_count {
                    if dom_vals[ci] == norm { dup = true; }
                }
                if !dup && st.domain_count < 6 {
                    ui.write_text_state(dom_ids[st.domain_count], norm);
                    st.domain_count += 1;
                    st.last_anim_ts = now_s;
                }
                st.invalid_kind = 0;
                ui.write_text_state(draft_id, "");
            } else {
                st.invalid_kind = 1;
            }
        }
    }

    // Re-read after potential edits
    let draft_cur = ui.read_text_state(draft_id, "");
    let r0 = ui.read_text_state(d0_id, "");
    let r1 = ui.read_text_state(d1_id, "");
    let r2 = ui.read_text_state(d2_id, "");
    let r3 = ui.read_text_state(d3_id, "");
    let r4 = ui.read_text_state(d4_id, "");
    let r5 = ui.read_text_state(d5_id, "");
    let cur_doms: const u8[:][6] = [r0, r1, r2, r3, r4, r5];
    let has_domains = st.domain_count > 0;

    let container_w = ui.viewport_w;
    let narrow = container_w < 740.0;
    let split_ratio: f32 = if container_w < 1040.0 { 0.48 } else { 0.50 };
    let left_pad: f32 = if container_w < 980.0 { 24.0 } else { 40.0 };
    let compact_side = container_w <= 1060.0;

    let pulse_alpha: f32 = if reduced {
        1.0
    } else {
        ui.request_animation_frame();
        0.675 + 0.325 * cos((elapsed_ms / 1600.0) * 6.2831853)
    };
    let drift_dx: f32 = if reduced {
        0.0
    } else {
        sin((now_s / 9.0) * 3.14159265) * 8.0
    };
    let glow_alpha: f32 = (if t.dark { 0.22 } else { 0.28 }) * (if ed_focused { 1.30 } else { 1.0 });

    // ---- Top 56px Bar ----
    let logout_id = kui_ui::eid_hash(str(st.id_str, "-logout-btn"));
    let logout_hov = ui.is_hovered(logout_id);
    if ui.was_clicked(logout_id) {
        st.toast_kind = 2;
        st.toast_ts = now_s;
    }

    var top_right = kui_ui::div(ui).flex_row().items_center().gap(12.0);
    if !narrow {
        top_right = top_right.child(
            kui_ui::div(ui).flex_row().items_center().gap(4.0).whitespace_nowrap()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Logged in as", "当前登录")).text_size(12.0).line_height(16.0).text_color(t.faint))
                .child(kui_ui::text_el(ui, "alex@northwind.com").text_size(12.0).line_height(16.0).text_color(t.muted))
        );
    }
    top_right = top_right.child(
        kui_ui::div(ui)
            .id_u64(logout_id).h(28.0).pl(8.0).pr(10.0).rounded(6.0)
            .bg(t.card).border_1().border_color(if logout_hov { t.line_firm } else { t.line })
            .cursor_pointer().flex_row().items_center().gap(6.0).whitespace_nowrap()
            .child(kui::pro_svg(ui, LOGOUT_SVG, 14.0, 24.0, t.faint))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Log out", "退出登录")).text_size(13.0).font_medium().text_color(t.ink))
    );

    let top_bar = kui_ui::div(ui)
        .w_full().h(56.0).flex_none().px_pad(if narrow { 16.0 } else { 24.0 })
        .flex_row().items_center().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0).whitespace_nowrap()
                .child(kui::pro_svg(ui, LUMEN_MARK_SVG, 20.0, 24.0, t.dark_fill))
                .child(kui_ui::text_el(ui, "Lumen").text_size(14.0).font_medium().text_color(t.ink))
        )
        .child(top_right);

    // ---- Bottom 48px Footer ----
    let terms_id = kui_ui::eid_hash(str(st.id_str, "-foot-terms"));
    let priv_id = kui_ui::eid_hash(str(st.id_str, "-foot-privacy"));
    let terms_hov = ui.is_hovered(terms_id);
    let priv_hov = ui.is_hovered(priv_id);
    if ui.was_clicked(terms_id) { st.toast_kind = 3; st.toast_ts = now_s; }
    if ui.was_clicked(priv_id) { st.toast_kind = 4; st.toast_ts = now_s; }

    let footer = kui_ui::div(ui)
        .w_full().h(48.0).flex_none().px_pad(if narrow { 20.0 } else { 24.0 })
        .flex_row().items_center().gap(16.0).whitespace_nowrap()
        .child(kui_ui::text_el(ui, "© 2026 Lumen").text_size(12.0).line_height(16.0).text_color(t.faint))
        .child(
            kui_ui::div(ui).id_u64(terms_id).rounded(4.0).cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Terms", "服务条款")).text_size(12.0).line_height(16.0).text_color(if terms_hov { t.muted } else { t.faint }))
        )
        .child(
            kui_ui::div(ui).id_u64(priv_id).rounded(4.0).cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Privacy", "隐私政策")).text_size(12.0).line_height(16.0).text_color(if priv_hov { t.muted } else { t.faint }))
        );

    // ---- Left Column Wizard ----
    let draft_norm = normalize_domain_buf(draft_cur);
    let can_add = draft_cur.len > 0;
    let can_go = has_domains || is_valid_domain(draft_norm);

    let add_btn_id = kui_ui::eid_hash(str(st.id_str, "-add-domain"));
    let add_hov = ui.is_hovered(add_btn_id);
    if ui.was_clicked(add_btn_id) && can_add {
        if is_valid_domain(draft_norm) {
            var dup = false;
            for ci in 0..st.domain_count {
                if cur_doms[ci] == draft_norm { dup = true; }
            }
            if !dup && st.domain_count < 6 {
                ui.write_text_state(dom_ids[st.domain_count], draft_norm);
                st.domain_count += 1;
                st.last_anim_ts = now_s;
            }
            st.invalid_kind = 0;
            ui.write_text_state(draft_id, "");
        } else {
            st.invalid_kind = 1;
        }
    }

    let go_btn_id = kui_ui::eid_hash(str(st.id_str, "-continue-btn"));
    let go_hov = ui.is_hovered(go_btn_id);
    if ui.was_clicked(go_btn_id) {
        if draft_cur.len > 0 {
            if is_valid_domain(draft_norm) {
                var dup = false;
                for ci in 0..st.domain_count {
                    if cur_doms[ci] == draft_norm { dup = true; }
                }
                if !dup && st.domain_count < 6 {
                    ui.write_text_state(dom_ids[st.domain_count], draft_norm);
                    st.domain_count += 1;
                    st.last_anim_ts = now_s;
                }
                st.invalid_kind = 0;
                ui.write_text_state(draft_id, "");
                st.toast_kind = 1;
                st.toast_ts = now_s;
            } else {
                st.invalid_kind = 1;
            }
        } else if st.domain_count == 0 {
            st.invalid_kind = 2;
        } else {
            st.invalid_kind = 0;
            st.toast_kind = 1;
            st.toast_ts = now_s;
        }
    }

    // Step dashes (Step 1 of 4)
    var step_dashes = kui_ui::div(ui).mb(20.0).flex_row().items_center().gap(4.0);
    for di in 0..4 {
        step_dashes = step_dashes.child(
            kui_ui::div(ui).w(16.0).h(3.0).rounded(2.0).bg(if di == 0 { t.dark_fill } else { t.line })
        );
    }

    // Inline editor display
    let ed_empty = draft_cur.len == 0;
    let ed_text_c = if st.invalid_kind == 1 { t.red } else if ed_empty { t.faint } else { t.ink };
    var ed_box = kui_ui::div(ui)
        .id_u64(ed.id).role(kgpui::Role.TextInput).tab_index(0)
        .flex_1().min_w_0().h_full().cursor_text()
        .flex_row().items_center().overflow_hidden()
        .child(kui_ui::text_el(ui, if ed_empty { "northwind.com" } else { draft_cur }).text_size(13.0).text_color(ed_text_c).whitespace_nowrap());
    if ed_focused {
        ed_box = ed_box.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).flex_none().bg(t.ink));
    }

    let add_btn = kui_ui::div(ui)
        .id_u64(add_btn_id).w(28.0).h(28.0).flex_none().rounded(8.0)
        .bg(t.card).border_1().border_color(if can_add && add_hov { t.line_firm } else { t.line })
        .opacity(if can_add { 1.0 } else { 0.45 })
        .cursor_pointer().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, t.ink));

    let go_btn = kui_ui::div(ui)
        .id_u64(go_btn_id).w(28.0).h(28.0).flex_none().rounded(8.0)
        .bg(t.dark_fill)
        .opacity(if can_go { if go_hov { 0.88 } else { 1.0 } } else { 0.45 })
        .cursor_pointer().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 14.0, t.on_dark));

    let box_border_c = if st.invalid_kind != 0 { t.red.opacity(0.65) } else if ed_focused { t.line_firm } else { t.line };

    // 3-lobe ambient aura + foreground 44px domain box
    let input_wrap = kui_ui::div(ui)
        .relative().w_full()
        .child(
            kui_ui::div(ui).absolute().left(drift_dx - 16.0).top(-18.0)
                .child(kui_ui::radial_glow_el(ui, 180.0, 82.0, t.blue.opacity(glow_alpha)))
        )
        .child(
            kui_ui::div(ui).absolute().left(110.0 + drift_dx * 0.5).top(-20.0)
                .child(kui_ui::radial_glow_el(ui, 180.0, 86.0, t.purple.opacity(glow_alpha)))
        )
        .child(
            kui_ui::div(ui).absolute().right(drift_dx - 16.0).top(-18.0)
                .child(kui_ui::radial_glow_el(ui, 170.0, 82.0, t.pink.opacity(glow_alpha)))
        )
        .child(
            kui_ui::div(ui)
                .relative().w_full().h(44.0).pl(14.0).pr(8.0).rounded(12.0)
                .bg(t.card).border_1().border_color(box_border_c)
                .flex_row().items_center().gap(6.0)
                .child(ed_box)
                .child(add_btn)
                .child(go_btn)
        );

    // Domain chips row + quick sample pills when empty so demo users can click or type
    var chips_row = kui_ui::div(ui)
        .w_full().mt(10.0).min_h(26.0)
        .flex_row().flex_wrap().justify_center().gap(6.0);

    var rm_dom: i64 = -1;
    var total_pages: i64 = 0;
    for ci in 0..st.domain_count {
        let dom_str = cur_doms[ci];
        total_pages += domain_page_estimate(dom_str);
        let rm_id = kui_ui::eid_hash(str(st.id_str, "-rm-dom-", ci));
        let rm_hov = ui.is_hovered(rm_id);
        if ui.was_clicked(rm_id) { rm_dom = ci; }

        var chip = kui_ui::div(ui)
            .h(26.0).pl(if ci == 0 { 6.0 } else { 9.0 }).pr(4.0).rounded(7.0)
            .bg(t.card).border_1().border_color(t.line)
            .flex_row().items_center().gap(6.0).whitespace_nowrap();
        if ci == 0 {
            chip = chip.child(render_monogram_tile(ui, t, dom_str, 16.0, 9.5));
        }
        chip = chip
            .child(kui_ui::text_el(ui, dom_str).text_size(13.0).font_medium().text_color(t.ink))
            .child(
                kui_ui::div(ui).id_u64(rm_id).w(18.0).h(18.0).rounded(4.0)
                    .bg(if rm_hov { t.line } else { kgpui::transparent_black() })
                    .cursor_pointer().flex_row().items_center().justify_center()
                    .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, if rm_hov { t.ink } else { t.faint }))
            );
        chips_row = chips_row.child(chip);
    }
    if rm_dom >= 0 && rm_dom < st.domain_count {
        for sh in rm_dom..(st.domain_count - 1) {
            ui.write_text_state(dom_ids[sh], cur_doms[sh + 1]);
        }
        st.domain_count -= 1;
        ui.write_text_state(dom_ids[st.domain_count], "");
        st.invalid_kind = 0;
    }

    // Quick-add suggestion chips when < 3 domains added
    let sug_doms: const u8[:][3] = ["northwind.com", "docs.northwind.com", "help.northwind.com"];
    for si in 0..3 {
        var already = false;
        for ci in 0..st.domain_count {
            if cur_doms[ci] == sug_doms[si] { already = true; }
        }
        if !already && st.domain_count < 3 {
            let sug_id = kui_ui::eid_hash(str(st.id_str, "-sug-", si));
            let sug_hov = ui.is_hovered(sug_id);
            if ui.was_clicked(sug_id) {
                ui.write_text_state(dom_ids[st.domain_count], sug_doms[si]);
                st.domain_count += 1;
                st.invalid_kind = 0;
                st.last_anim_ts = now_s;
            }
            chips_row = chips_row.child(
                kui_ui::div(ui)
                    .id_u64(sug_id).h(24.0).px_pad(8.0).rounded(7.0)
                    .bg(if sug_hov { t.sk } else { t.side }).border_1().border_color(if sug_hov { t.line_firm } else { t.line })
                    .cursor_pointer().flex_row().items_center().gap(4.0).whitespace_nowrap()
                    .child(kui::pro_icon(ui, kui::ProIcon.Plus, 10.0, t.faint))
                    .child(kui_ui::text_el(ui, sug_doms[si]).text_size(11.5).text_color(if sug_hov { t.ink } else { t.muted }))
            );
        }
    }

    var form_col = kui_ui::div(ui).w_full().mt(24.0).flex_col().items_center()
        .child(input_wrap)
        .child(chips_row);

    if st.invalid_kind != 0 {
        let err_msg = if st.invalid_kind == 1 {
            kui::tr(ui, "Enter a valid domain like northwind.com or docs.northwind.com", "请输入有效域名，例如 northwind.com 或 docs.northwind.com")
        } else {
            kui::tr(ui, "Add your company website domain to continue.", "请先添加至少一个公司网站域名后再继续。")
        };
        form_col = form_col.child(
            kui_ui::div(ui).mt(8.0)
                .child(kui_ui::text_el(ui, err_msg).text_size(12.0).line_height(16.0).text_color(t.red).text_center())
        );
    }

    if st.domain_count > 0 {
        let fold_id = kui_ui::eid_hash(str(st.id_str, "-crawl-fold-btn"));
        if ui.was_clicked(fold_id) {
            st.crawl_details_open = !st.crawl_details_open;
        }
        let scan_dt: f32 = if st.last_anim_ts > 0.0 { kui_ui::clampf((now_s - st.last_anim_ts) / 0.70, 0.0, 1.0) } else { 1.0 };
        let scan_ratio: f32 = if reduced || scan_dt >= 1.0 { 1.0 } else { 0.42 + 0.58 * scan_dt };

        let crawl_lbl_el = if is_zh {
            kui_ui::text_el(ui, str("已扫描 ", st.domain_count, " 个来源 · 发现约 ", total_pages, " 个页面")).text_size(12.0).font_medium().text_color(t.ink)
        } else {
            kui_ui::text_el(ui, str("Scanned ", st.domain_count, if st.domain_count == 1 { " source" } else { " sources" }, " · ~", total_pages, " pages discovered")).text_size(12.0).font_medium().text_color(t.ink)
        };

        var crawl_card = kui_ui::div(ui)
            .w_full().mt(12.0).p(10.0).rounded(10.0)
            .bg(t.card).border_1().border_color(t.line).flex_col()
            .child(
                kui_ui::div(ui).id_u64(fold_id).w_full().cursor_pointer()
                    .flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(7.0)
                            .child(kui_ui::div(ui).w(6.0).h(6.0).flex_none().rounded_full().bg(t.green))
                            .child(crawl_lbl_el)
                    )
                    .child(kui::pro_icon(ui, if st.crawl_details_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 12.0, t.faint))
            )
            .child(kui_ui::div(ui).w_full().mt(7.0).child(kui::pro_spring_bar(ui, scan_ratio, t.blue, 3.0)));

        if st.crawl_details_open {
            var facts_rows = kui_ui::div(ui).w_full().pt(8.0).mt(8.0).border_t_1().border_color(t.line).flex_col().gap(5.0);
            let show_n = if st.domain_count < 3 { st.domain_count } else { 3 };
            for fi in 0..show_n {
                let d_s = cur_doms[fi];
                let kind = infer_source_kind(ui, d_s);
                let p_est = domain_page_estimate(d_s);
                let p_el = if is_zh {
                    kui_ui::text_el(ui, str(p_est, " 页")).text_size(12.0).text_color(t.faint)
                } else {
                    kui_ui::text_el(ui, str(p_est, " pages")).text_size(12.0).text_color(t.faint)
                };
                facts_rows = facts_rows.child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                        .child(
                            kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(6.0)
                                .child(kui::pro_icon(ui, kui::ProIcon.Globe, 12.0, t.muted))
                                .child(kui_ui::text_el(ui, d_s).text_size(12.0).font_medium().text_color(t.ink).truncate())
                        )
                        .child(
                            kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0).whitespace_nowrap()
                                .child(
                                    kui_ui::div(ui).px_pad(5.0).py_pad(1.0).rounded(4.0).bg(t.line)
                                        .child(kui_ui::text_el(ui, kind).text_size(11.0).text_color(t.muted))
                                )
                                .child(p_el)
                        )
                );
            }
            crawl_card = crawl_card.child(facts_rows);
        }
        form_col = form_col.child(crawl_card);
    }

    if st.invalid_kind == 0 && st.domain_count > 0 {
        form_col = form_col.child(
            kui_ui::div(ui).mt(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add another domain or press Enter to continue", "可继续添加更多域名，或直接按回车进入下一步")).text_size(12.0).line_height(16.0).text_color(t.faint).text_center())
        );
    }

    let left_w: f32 = if narrow { container_w } else { container_w * split_ratio };
    let left_main = kui_ui::div(ui)
        .w(left_w).flex_1().min_h(0.0).px_pad(if narrow { 20.0 } else { left_pad }).py_pad(16.0)
        .flex_col().items_center().justify_center()
        .child(
            kui_ui::div(ui).w_full().max_w(440.0).flex_col().items_center()
                .child(step_dashes)
                .child(kui_ui::text_el(ui, kui::tr(ui, "What's your company's website?", "您的公司网站是什么？")).text_size(24.0).line_height(32.0).font_medium().text_color(t.ink).text_center())
                .child(
                    kui_ui::div(ui).mt(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Your assistant learns from it. Add your docs or help center, too.", "助手将从中学习知识，也可同时添加文档站或帮助中心。")).text_size(13.0).line_height(20.0).text_color(t.muted).text_center())
                )
                .child(form_col)
        );

    // ---- Root Container ----
    var root = kui_ui::div(ui)
        .w_full().h_full().relative().bg(t.bg).overflow_hidden().flex_col();

    // ---- Right Decorative Glided Dashboard Preview (desktop / tablet) ----
    if !narrow {
        let primary_dom = if has_domains { cur_doms[0] } else { "" };
        let brand_buf = derive_brand_title_buf(primary_dom);

        // Decorative sidebar
        var ws_head = kui_ui::div(ui).h(32.0).px_pad(if compact_side { 0.0 } else { 8.0 }).rounded(8.0).flex_row().items_center().gap(8.0);
        if compact_side { ws_head = ws_head.justify_center(); }
        if has_domains {
            ws_head = ws_head.child(render_monogram_tile(ui, t, brand_buf, 18.0, 10.5));
            if !compact_side {
                ws_head = ws_head
                    .child(kui_ui::text_el(ui, brand_buf).text_size(13.0).font_medium().text_color(t.ink).truncate())
                    .child(kui_ui::div(ui).w(4.0).h(4.0).rounded_full().bg(t.faint.opacity(0.6)));
            }
        } else {
            ws_head = ws_head.child(render_sk_bar(ui, t, 16.0, 16.0, 4.0));
            if !compact_side {
                ws_head = ws_head
                    .child(render_sk_bar(ui, t, 64.0, 8.0, 4.0))
                    .child(kui_ui::div(ui).w(4.0).h(4.0).rounded_full().bg(t.faint.opacity(0.6)));
            }
        }

        var side_col = kui_ui::div(ui)
            .w(if compact_side { 52.0 } else { 178.0 }).flex_none()
            .px_pad(if compact_side { 8.0 } else { 12.0 }).py_pad(10.0)
            .flex_col().gap(18.0)
            .child(ws_head);

        let nav_ws: f32[8] = [76.0, 68.0, 60.0, 76.0, 80.0, 72.0, 56.0, 64.0];
        for g_i in 0..4 {
            var grp = kui_ui::div(ui).px_pad(if compact_side { 0.0 } else { 4.0 }).flex_col().gap(10.0);
            if compact_side { grp = grp.items_center(); }
            if !compact_side { grp = grp.child(render_sk_bar(ui, t, 30.0, 6.0, 3.0)); }
            for k in 0..2 {
                var item = kui_ui::div(ui).flex_row().items_center().gap(10.0)
                    .child(render_sk_bar(ui, t, 10.0, 10.0, 3.0));
                if !compact_side {
                    item = item.child(render_sk_bar(ui, t, nav_ws[g_i * 2 + k], 8.0, 4.0));
                }
                grp = grp.child(item);
            }
            side_col = side_col.child(grp);
        }

        // Body top bar
        let body_bar = kui_ui::div(ui)
            .w_full().h(42.0).flex_none().px_pad(14.0).border_b_1().border_color(t.line)
            .flex_row().items_center().justify_between()
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(10.0)
                    .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 14.0, t.faint))
                    .child(if has_domains {
                        kui_ui::text_el(ui, kui::tr(ui, "Knowledge", "知识库")).text_size(12.5).font_medium().text_color(t.muted)
                    } else {
                        render_sk_bar(ui, t, 76.0, 8.0, 4.0)
                    })
            )
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(6.0)
                    .child(
                        kui_ui::div(ui).w(24.0).h(24.0).rounded(6.0).bg(t.side).border_1().border_color(t.line)
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Thread, 13.0, t.faint))
                    )
                    .child(
                        kui_ui::div(ui).w(24.0).h(24.0).rounded(6.0).bg(t.side).border_1().border_color(t.line)
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_svg(ui, HELP_CIRCLE_SVG, 13.0, 24.0, t.faint))
                    )
            );

        // Tabs row
        var tabs_row = kui_ui::div(ui)
            .w_full().px_pad(14.0).py_pad(8.0).border_b_1().border_color(t.line)
            .flex_row().items_center().gap(6.0).overflow_hidden();
        let tab_sks: f32[4] = [62.0, 52.0, 74.0, 58.0];
        for ti in 0..4 {
            let on = has_domains && ti == 2;
            let t_lbl = if ti == 0 { kui::tr(ui, "Overview", "概览") }
                else if ti == 1 { kui::tr(ui, "Threads", "会话") }
                else if ti == 2 { kui::tr(ui, "Knowledge", "知识库") }
                else { kui::tr(ui, "Analytics", "分析") };
            var tab = kui_ui::div(ui)
                .h(26.0).pl(8.0).pr(10.0).rounded(7.0)
                .bg(if on { t.side } else { kgpui::transparent_black() })
                .border_1().border_color(if on { t.line_firm } else { t.line })
                .flex_row().items_center().gap(6.0).whitespace_nowrap()
                .child(render_sk_bar(ui, t, 8.0, 8.0, 3.0));
            if has_domains {
                var tx = kui_ui::text_el(ui, t_lbl).text_size(11.5).text_color(if on { t.ink } else { t.muted });
                if on { tx = tx.font_medium(); }
                tab = tab.child(tx);
            } else {
                tab = tab.child(render_sk_bar(ui, t, tab_sks[ti], 7.0, 4.0));
            }
            tabs_row = tabs_row.child(tab);
        }

        // Peeking 28-bar chart section
        var bars_el = kui_ui::div(ui).flex_1().min_w_0().h(52.0).flex_row().items_end().gap(4.0);
        for bi in 0..28 {
            bars_el = bars_el.child(
                kui_ui::div(ui).flex_1().min_w_0().h(CHART_BARS[bi] * 48.0).rounded_tl(2.0).rounded_tr(2.0).bg(t.sk)
            );
        }
        let chart_peek = kui_ui::div(ui)
            .w_full().rounded(10.0).border_1().border_color(t.line).overflow_hidden().p(10.0)
            .child(bars_el);

        // Center-stage Knowledge Table
        let know_head = if has_domains {
            kui_ui::div(ui).flex_col().gap(3.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Knowledge", "知识库")).text_size(13.5).font_medium().text_color(t.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Pages and help centers your assistant learns from", "助手回答问题时实时检索的网站与文档来源")).text_size(11.5).text_color(t.muted))
        } else {
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(render_sk_bar(ui, t, 68.0, 10.0, 4.0))
                .child(render_sk_bar(ui, t, 220.0, 8.0, 4.0))
        };

        var know_table = kui_ui::div(ui)
            .w_full().rounded(10.0).border_1().border_color(t.line).overflow_hidden().flex_col()
            .child(
                kui_ui::div(ui).w_full().h(32.0).bg(t.side).border_b_1().border_color(t.line).flex_row()
                    .child(kui_ui::div(ui).w(36.0).flex_none().border_r_1().border_color(t.line).flex_row().items_center().justify_center().child(render_sk_bar(ui, t, 10.0, 7.0, 3.0)))
                    .child(
                        kui_ui::div(ui).w(164.0).flex_none().px_pad(10.0).border_r_1().border_color(t.line).flex_row().items_center()
                            .child(if has_domains { kui_ui::text_el(ui, kui::tr(ui, "Source", "域名来源")).text_size(11.0).font_medium().text_color(t.muted) } else { render_sk_bar(ui, t, 52.0, 7.0, 3.0) })
                    )
                    .child(
                        kui_ui::div(ui).w(90.0).flex_none().px_pad(10.0).border_r_1().border_color(t.line).flex_row().items_center()
                            .child(if has_domains { kui_ui::text_el(ui, kui::tr(ui, "Type", "类型")).text_size(11.0).font_medium().text_color(t.muted) } else { render_sk_bar(ui, t, 36.0, 7.0, 3.0) })
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().px_pad(10.0).flex_row().items_center()
                            .child(if has_domains { kui_ui::text_el(ui, kui::tr(ui, "Status", "状态")).text_size(11.0).font_medium().text_color(t.muted) } else { render_sk_bar(ui, t, 64.0, 7.0, 3.0) })
                    )
            );

        let row_slots: i64 = if st.domain_count > 5 { st.domain_count } else { 5 };
        for ri in 0..row_slots {
            let is_last = ri + 1 == row_slots;
            if ri < st.domain_count {
                let dom_r = cur_doms[ri];
                let kind_r = infer_source_kind(ui, dom_r);
                let pages_r = domain_page_estimate(dom_r);
                let status_el = if is_zh {
                    kui_ui::text_el(ui, str("实时同步 · ", pages_r, " 页")).text_size(10.5).font_medium().text_color(t.green_ink)
                } else {
                    kui_ui::text_el(ui, str("Live · ", pages_r, " pages")).text_size(10.5).font_medium().text_color(t.green_ink)
                };
                var tr_row = kui_ui::div(ui).w_full().h(32.0).flex_row()
                    .child(
                        kui_ui::div(ui).w(36.0).flex_none().border_r_1().border_color(t.line)
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::div(ui).w(7.0).h(7.0).rounded_full().bg(t.green.opacity(pulse_alpha)))
                    )
                    .child(
                        kui_ui::div(ui).w(164.0).flex_none().px_pad(10.0).border_r_1().border_color(t.line)
                            .flex_row().items_center().gap(6.0).overflow_hidden()
                            .child(if ri == 0 { render_monogram_tile(ui, t, dom_r, 15.0, 9.0) } else { kui::pro_icon(ui, kui::ProIcon.Globe, 12.0, t.muted) })
                            .child(kui_ui::text_el(ui, dom_r).text_size(12.0).font_medium().text_color(t.ink).truncate())
                    )
                    .child(
                        kui_ui::div(ui).w(90.0).flex_none().px_pad(10.0).border_r_1().border_color(t.line)
                            .flex_row().items_center()
                            .child(
                                kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(t.line).flex_row().items_center().whitespace_nowrap()
                                    .child(kui_ui::text_el(ui, kind_r).text_size(10.5).font_medium().text_color(t.muted))
                            )
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().px_pad(10.0).flex_row().items_center()
                            .child(
                                kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(t.green_soft).flex_row().items_center().gap(4.0).whitespace_nowrap()
                                    .child(kui_ui::div(ui).w(5.0).h(5.0).rounded_full().bg(t.green_ink.opacity(pulse_alpha)))
                                    .child(status_el)
                            )
                    );
                if !is_last { tr_row = tr_row.border_b_1().border_color(t.line); }
                know_table = know_table.child(tr_row);
            } else {
                var sk_row = kui_ui::div(ui).w_full().h(32.0).opacity(if has_domains { 0.45 } else { 1.0 }).flex_row()
                    .child(kui_ui::div(ui).w(36.0).flex_none().border_r_1().border_color(t.line).flex_row().items_center().justify_center().child(render_sk_bar(ui, t, 10.0, 7.0, 3.0)))
                    .child(kui_ui::div(ui).w(164.0).flex_none().px_pad(10.0).border_r_1().border_color(t.line).flex_row().items_center().gap(6.0).child(render_sk_bar(ui, t, 9.0, 9.0, 3.0)).child(render_sk_bar(ui, t, 92.0, 7.0, 3.0)))
                    .child(kui_ui::div(ui).w(90.0).flex_none().px_pad(10.0).border_r_1().border_color(t.line).flex_row().items_center().gap(6.0).child(render_sk_bar(ui, t, 46.0, 7.0, 3.0)))
                    .child(kui_ui::div(ui).flex_1().min_w_0().px_pad(10.0).flex_row().items_center().gap(6.0).child(render_sk_bar(ui, t, 78.0, 7.0, 3.0)));
                if !is_last { sk_row = sk_row.border_b_1().border_color(t.line); }
                know_table = know_table.child(sk_row);
            }
        }

        // Live Q&A Preview card
        let asst_name_el = if has_domains {
            kui_ui::text_el(ui, str(brand_buf, " Assistant")).text_size(11.5).font_medium().text_color(t.muted)
        } else {
            kui_ui::text_el(ui, kui::tr(ui, "Assistant", "智能助手")).text_size(11.5).font_medium().text_color(t.muted)
        };

        var qa_foot = kui_ui::div(ui).pl(26.0).flex_row().items_center().gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "It answers everything itself", "所有问题均由助手独立解答")).text_size(11.5).text_color(t.muted));
        if has_domains {
            qa_foot = qa_foot.child(
                kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(t.blue.opacity(0.12))
                    .flex_row().items_center().whitespace_nowrap()
                    .child(kui_ui::text_el(ui, str(primary_dom, "/pricing")).text_size(10.5).font_medium().text_color(t.blue))
            );
        }

        let chat_card = kui_ui::div(ui)
            .w_full().p(14.0).rounded(10.0).border_1().border_color(t.line).flex_col().gap(10.0)
            .child(
                kui_ui::div(ui).flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(8.0).child(render_agent_mark(ui, "customer", t.ink, true, false, elapsed_ms, reduced)))
                    .child(
                        kui_ui::div(ui).px_pad(12.0).py_pad(8.0)
                            .rounded_tl(4.0).rounded_tr(12.0).rounded_bl(12.0).rounded_br(12.0)
                            .bg(t.card).border_1().border_color(t.line)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Can I change my plan mid-month?", "月中可以随时更换套餐吗？")).text_size(12.5).text_color(t.ink))
                    )
            )
            .child(
                kui_ui::div(ui).flex_row().items_start().gap(10.0)
                    .child(kui_ui::div(ui).mt(24.0).child(render_agent_mark(ui, "lumen-assistant", t.blue, false, has_domains, elapsed_ms, reduced)))
                    .child(
                        kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(4.0)
                            .child(kui_ui::div(ui).pl(2.0).child(asst_name_el))
                            .child(
                                kui_ui::div(ui).px_pad(12.0).py_pad(9.0)
                                    .rounded_tl(4.0).rounded_tr(12.0).rounded_bl(12.0).rounded_br(12.0)
                                    .bg(t.side).border_1().border_color(t.line)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Yes. You can change your plan at any time; the difference is prorated.", "可以的，您可以随时变更套餐，剩余周期差价会自动按天数折算。")).text_size(12.5).line_height(18.0).text_color(t.ink))
                            )
                    )
            )
            .child(qa_foot);

        let body_col = kui_ui::div(ui)
            .flex_1().min_w_0().mt(8.0).mb(8.0).rounded_tl(10.0).rounded_bl(10.0)
            .bg(t.card).border_1().border_color(t.line).flex_col().overflow_hidden()
            .child(body_bar)
            .child(tabs_row)
            .child(
                kui_ui::div(ui).w_full().px_pad(14.0).pt(12.0).pb(24.0).flex_col().gap(16.0)
                    .child(chart_peek)
                    .child(kui_ui::div(ui).w_full().flex_col().gap(10.0).child(know_head).child(know_table))
                    .child(chat_card)
            );

        let win_box = kui_ui::div(ui)
            .w_full().rounded_tl(12.0).bg(t.page).border_t_1().border_l_1().border_color(t.line)
            .overflow_hidden().flex_row()
            .child(side_col)
            .child(body_col);

        let preview_layer = kui_ui::div(ui)
            .absolute().top(56.0).bottom(0.0).left(container_w * split_ratio).right(0.0)
            .pt(12.0).pl(8.0).overflow_hidden()
            .child(win_box)
            .child(
                kui_ui::div(ui).absolute().top(0.0).left(0.0).right(0.0).h(28.0)
                    .bg_gradient(t.bg, t.bg.opacity(0.0), 1.5707963)
            )
            .child(
                kui_ui::div(ui).absolute().bottom(0.0).left(0.0).right(0.0).h(64.0)
                    .bg_gradient(t.bg.opacity(0.0), t.bg, 1.5707963)
            );

        root = root.child(preview_layer);
    }

    root = root.child(top_bar).child(left_main).child(footer);

    if st.toast_kind != 0 && (now_s - st.toast_ts) < 2.6 {
        let msg = if st.toast_kind == 1 {
            kui::tr(ui, "Domains saved — continuing to brand setup", "域名已保存，正在进入品牌设置")
        } else if st.toast_kind == 2 {
            kui::tr(ui, "Signed out of alex@northwind.com", "已退出 alex@northwind.com")
        } else if st.toast_kind == 3 {
            kui::tr(ui, "Lumen Terms of Service", "Lumen 服务条款")
        } else {
            kui::tr(ui, "Lumen Privacy Policy", "Lumen 隐私政策")
        };
        root = root.child(
            kui_ui::div(ui).absolute().bottom(18.0).left(24.0)
                .child(kui::pro_toast_banner(ui, msg, t.blue))
        );
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("onboarding-website-demo-st");
    var st = new("onboarding-website-demo");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let p0 = r.int_val;
            st.domain_count = p0 & 7;
            st.invalid_kind = (p0 >> 3) & 3;
            st.toast_kind = (p0 >> 5) & 7;
            st.crawl_details_open = r.bool_val;
            st.toast_ts = r.float_val;
            st.last_anim_ts = r.float_val2;
        }
    }

    let out = render(st, ui);

    {
        let w .= ui.state_of(sid);
        w.initialized = true;
        w.int_val = (st.domain_count & 7)
            | ((st.invalid_kind & 3) << 3)
            | ((st.toast_kind & 7) << 5);
        w.bool_val = st.crawl_details_open;
        w.float_val = st.toast_ts;
        w.float_val2 = st.last_anim_ts;
    }
    out
}
