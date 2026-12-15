// OnboardingBrandScreen — Step 2 of 4 company identity, short-form aliases,
// brand accent swatches + custom hex, and live Card / Chat / Email assistant preview.
// Faithful 1:1 pure-K source-to-source port of KUI registry/src/components/onboarding_brand.rs.

namespace kui_onboarding_brand;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

// --- Authoritative Inline SVG Artwork & Layout Constants (verbatim from onboarding_brand.rs) ---

const LUMEN_MARK_SVG: const u8[:] = "<rect x=\"3\" y=\"3\" width=\"11\" height=\"11\" rx=\"2.6\" fill=\"currentColor\"></rect><path d=\"M16.5 9H18.4C19.8359 9 21 10.1641 21 11.6V18.4C21 19.8359 19.8359 21 18.4 21H11.6C10.1641 21 9 19.8359 9 18.4V16.5H14C15.3807 16.5 16.5 15.3807 16.5 14V9Z\" fill=\"currentColor\"></path>";

const LOGOUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

const HELP_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></circle><path d=\"M9.5 9.5C9.5 8.11929 10.6193 7 12 7C13.3807 7 14.5 8.11929 14.5 9.5C14.5 10.3569 14.0689 11.1131 13.4117 11.5636C12.7283 12.0319 12 12.6716 12 13.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M12.125 16.75H12M12.25 16.75C12.25 16.8881 12.1381 17 12 17C11.8619 17 11.75 16.8881 11.75 16.75C11.75 16.6119 11.8619 16.5 12 16.5C12.1381 16.5 12.25 16.6119 12.25 16.75Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

const CHART_BAR_PCTS: f32[28] = [
    0.36, 0.45, 0.40, 0.54, 0.49, 0.63, 0.56, 0.47, 0.67, 0.74, 0.65, 0.78, 0.72, 0.58,
    0.67, 0.80, 0.87, 0.78, 0.69, 0.83, 0.92, 0.85, 0.76, 0.89, 0.96, 0.87, 1.00, 0.94,
];

// Exact 7 sidebar skeleton nav groups (16 items total) from SIDE_NAV_GROUPS in onboarding_brand.rs
const SIDE_NAV_WIDTHS: f32[16] = [
    75.0, 67.0,
    59.0, 75.0,
    80.0, 72.0,
    56.0, 64.0,
    83.0, 69.0, 59.0,
    72.0, 64.0,
    80.0, 56.0, 67.0,
];
const SIDE_NAV_OFFSETS: i64[7] = [0, 2, 4, 6, 8, 11, 13];
const SIDE_NAV_COUNTS: i64[7] = [2, 2, 2, 2, 3, 2, 3];

const BRAND_SWATCH_HEXES: u32[6] = [
    0x0190fe, // Sky
    0x635bff, // Indigo
    0xa651f0, // Violet
    0x1e8a4f, // Emerald
    0xe88b00, // Amber
    0xee3e9e, // Rose
];
const BRAND_SWATCH_NAMES: (const u8[:])[6] = [
    "Sky", "Indigo", "Violet", "Emerald", "Amber", "Rose",
];

const HEX_PRESETS: u32[2] = [0x0f766e, 0xc2410c];
const HEX_PRESET_CODES: (const u8[:])[2] = ["#0F766E", "#C2410C"];

const AURA_INSET_Y: f32[4] = [-16.0, -11.0, -7.0, -3.0];
const AURA_INSET_X: f32[4] = [-24.0, -18.0, -12.0, -6.0];
const AURA_RADIUS: f32[4] = [32.0, 26.0, 22.0, 16.0];

const KPI_LABEL_WIDTHS: f32[3] = [64.0, 52.0, 72.0];
const CHART_HAIRLINE_FRACS: f32[4] = [0.0, 0.25, 0.50, 0.75];

const MAX_BRAND_NAMES: i64 = 16;

// --- Public Domain Types & Events (1:1 parity with Rust onboarding_brand.rs) ---

enum BrandSpecimenMode {
    Card,
    Chat,
    Email,
}

fn specimen_mode_str(mode: BrandSpecimenMode) -> const u8[:] {
    match mode {
        Card => "card",
        Chat => "chat",
        Email => "email",
    }
}

fn specimen_mode_label(ui: const kui_ui::Ui&, mode: BrandSpecimenMode) -> const u8[:] {
    match mode {
        Card => kui::tr(ui, "Card", "名片"),
        Chat => kui::tr(ui, "Chat", "对话"),
        Email => kui::tr(ui, "Email", "邮件"),
    }
}

fn specimen_mode_index(mode: BrandSpecimenMode) -> i64 {
    match mode {
        Card => 0,
        Chat => 1,
        Email => 2,
    }
}

fn specimen_mode_from_index(idx: i64) -> BrandSpecimenMode {
    if idx == 1 { return BrandSpecimenMode.Chat; }
    if idx == 2 { return BrandSpecimenMode.Email; }
    BrandSpecimenMode.Card
}

enum OnboardingBrandEvent {
    Continue { names: u8[..80][..16] },
    Change { names: u8[..80][..16] },
    BrandColorChanged { has_color: bool, hex: u32 },
    Back,
    Logout,
    OpenLegal { target: u8[..16] },
}

enum BrandErrorKind {
    None,
    AlreadyAdded,
    EmptyContinue,
    InvalidHex,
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

// --- Pure String / Domain / Hex Helpers ---

fn buf16(src: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    var n = min(src.len, 16);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(src.len, 64);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf80(src: const u8[:]) -> u8[..80] {
    var out: u8[..80] = [];
    var n = min(src.len, 80);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var n = min(src.len, 128);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(src[0..n]); }
    out
}

fn is_ascii_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\n' || b == '\r'
}

fn is_alnum_byte(b: u8) -> bool {
    (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b >= 0x80
}

fn trim_ws_bounds(src: const u8[:]) -> i64, i64 {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && is_ascii_ws(src[lo]) { lo += 1; }
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    return lo, hi;
}

fn trim_ws_buf80(src: const u8[:]) -> u8[..80] {
    let lo, hi = trim_ws_bounds(src);
    buf80(src[lo..hi])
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

fn starts_with_bytes(hay: const u8[:], prefix: const u8[:]) -> bool {
    if prefix.len > hay.len { return false; }
    for i in 0..prefix.len {
        if hay[i] != prefix[i] { return false; }
    }
    true
}

fn is_ignored_subdomain(label: const u8[:]) -> bool {
    eq_ci(label, "www")
        || eq_ci(label, "docs")
        || eq_ci(label, "help")
        || eq_ci(label, "support")
        || eq_ci(label, "app")
        || eq_ci(label, "api")
        || eq_ci(label, "blog")
}

// Derive a clean Title-Case company name from a domain or URL string.
// Exact 1:1 port of Rust `extract_brand_name(&str)` (onboarding_brand.rs:67-117).
fn extract_brand_name(domain: const u8[:]) -> u8[..80] {
    let lo, hi = trim_ws_bounds(domain);
    var start = lo;
    let trimmed = domain[lo..hi];
    if starts_with_bytes(trimmed, "https://") {
        start = lo + 8;
    } else if starts_with_bytes(trimmed, "http://") {
        start = lo + 7;
    }
    var end = start;
    while end < hi {
        let ch = domain[end];
        if ch == '/' || ch == '?' || ch == '#' || ch == ':' { break; }
        end += 1;
    }
    while start < end && domain[start] == '.' { start += 1; }
    while end > start && domain[end - 1] == '.' { end -= 1; }

    var lbl_starts: i64[16] = [0; 16];
    var lbl_ends: i64[16] = [0; 16];
    var lbl_count: i64 = 0;
    var seg_start = start;
    for i in start..(end + 1) {
        if i == end || domain[i] == '.' {
            if i > seg_start && lbl_count < 16 {
                lbl_starts[lbl_count] = seg_start;
                lbl_ends[lbl_count] = i;
                lbl_count += 1;
            }
            seg_start = i + 1;
        }
    }

    var chosen_lo: i64 = 0;
    var chosen_hi: i64 = 0;
    if lbl_count == 1 {
        chosen_lo = lbl_starts[0];
        chosen_hi = lbl_ends[0];
    } else if lbl_count >= 2 {
        let first_lbl = domain[lbl_starts[0]..lbl_ends[0]];
        if lbl_count >= 3 && is_ignored_subdomain(first_lbl) {
            chosen_lo = lbl_starts[1];
            chosen_hi = lbl_ends[1];
        } else {
            chosen_lo = lbl_starts[0];
            chosen_hi = lbl_ends[0];
        }
    }

    var out: u8[..80] = [];
    var w_start = chosen_lo;
    for i in chosen_lo..(chosen_hi + 1) {
        if i == chosen_hi || domain[i] == '-' || domain[i] == '_' {
            if i > w_start {
                var has_alnum = false;
                for j in w_start..i {
                    if is_alnum_byte(domain[j]) { has_alnum = true; break; }
                }
                if has_alnum {
                    if out.len > 0 && out.len < 80 { out.push(' '); }
                    var pos = w_start;
                    var first_char = true;
                    while pos < i && out.len < 80 {
                        let b = domain[pos];
                        if b < 0x80 {
                            if first_char {
                                out.push(if b >= 'a' && b <= 'z' { b - 32 } else { b });
                            } else {
                                out.push(if b >= 'A' && b <= 'Z' { b + 32 } else { b });
                            }
                            pos += 1;
                        } else {
                            let _, nxt = kui_ui::utf8_next(domain, pos);
                            let stop = min(nxt, i);
                            if out.len + (stop - pos) <= 80 {
                                out.append(domain[pos..stop]);
                            }
                            pos = stop;
                        }
                        first_char = false;
                    }
                }
            }
            w_start = i + 1;
        }
    }

    if out.len == 0 {
        return buf80("Workspace");
    }
    out
}

fn initial_char_buf(text: const u8[:]) -> u8[..8] {
    var out: u8[..8] = [];
    var pos: i64 = 0;
    while pos < text.len {
        let b = text[pos];
        if (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') {
            out.push(if b >= 'a' && b <= 'z' { b - 32 } else { b });
            return out;
        }
        if b >= 0x80 {
            let _, nxt = kui_ui::utf8_next(text, pos);
            let span = min(nxt - pos, 8);
            if span > 0 { out.append(text[pos..(pos + span)]); return out; }
        }
        pos += 1;
    }
    out.push('N');
    out
}

fn hex_nibble(b: u8) -> i64 {
    if b >= '0' && b <= '9' { return (b - '0') as i64; }
    if b >= 'a' && b <= 'f' { return (b - 'a' + 10) as i64; }
    if b >= 'A' && b <= 'F' { return (b - 'A' + 10) as i64; }
    -1
}

// Parse `#RRGGBB`, `RRGGBB`, `#RGB`, or `RGB` hex strings.
fn parse_hex_color(raw: const u8[:]) -> u32, bool {
    let lo, hi = trim_ws_bounds(raw);
    var s = lo;
    if s < hi && raw[s] == '#' { s += 1; }
    let n = hi - s;
    if n == 6 {
        var val: u32 = 0;
        for i in 0..6 {
            let d = hex_nibble(raw[s + i]);
            if d < 0 { return 0, false; }
            val = (val << 4) | (d as u32);
        }
        return val, true;
    }
    if n == 3 {
        let r = hex_nibble(raw[s]);
        let g = hex_nibble(raw[s + 1]);
        let b = hex_nibble(raw[s + 2]);
        if r < 0 || g < 0 || b < 0 { return 0, false; }
        let rr = ((r << 4) | r) as u32;
        let gg = ((g << 4) | g) as u32;
        let bb = ((b << 4) | b) as u32;
        return (rr << 16) | (gg << 8) | bb, true;
    }
    return 0, false;
}

fn format_hex_upper(hex: u32) -> u8[..16] {
    let digits: const u8[:] = "0123456789ABCDEF";
    var out: u8[..16] = [];
    out.push('#');
    out.push(digits[((hex >> 20) & 0xF) as i64]);
    out.push(digits[((hex >> 16) & 0xF) as i64]);
    out.push(digits[((hex >> 12) & 0xF) as i64]);
    out.push(digits[((hex >> 8) & 0xF) as i64]);
    out.push(digits[((hex >> 4) & 0xF) as i64]);
    out.push(digits[(hex & 0xF) as i64]);
    out
}

fn is_comma_delimiter(s: const u8[:], pos: i64) -> i64 {
    if pos < s.len && s[pos] == ',' { return 1; }
    // Fullwidth comma U+FF0C '，' = UTF-8 bytes 0xEF, 0xBC, 0x8C
    if pos + 2 < s.len && s[pos] == 0xEF && s[pos + 1] == 0xBC && s[pos + 2] == 0x8C {
        return 3;
    }
    0
}

fn find_last_comma_delim(s: const u8[:]) -> i64, i64 {
    var last_pos: i64 = -1;
    var last_len: i64 = 0;
    var i: i64 = 0;
    while i < s.len {
        let dlen = is_comma_delimiter(s, i);
        if dlen > 0 {
            last_pos = i;
            last_len = dlen;
            i += dlen;
        } else {
            i += 1;
        }
    }
    return last_pos, last_len;
}

fn clone_names(src: const u8[..80][..16]&) -> u8[..80][..16] {
    var out: u8[..80][..16] = [];
    for i in 0..src.len {
        out.push(src[i]);
    }
    out
}

fn utf8_prefix_chars(src: const u8[:], char_count: i64) -> u8[..128] {
    var out: u8[..128] = [];
    var off: i64 = 0;
    var taken: i64 = 0;
    while off < src.len && taken < char_count {
        let _, nxt = kui_ui::utf8_next(src, off);
        let stop = if nxt <= off { off + 1 } else { nxt };
        if out.len + (stop - off) <= 128 {
            out.append(src[off..stop]);
        }
        off = stop;
        taken += 1;
    }
    out
}

// --- Screen State & Public Builder / Method API ---

struct OnboardingBrandScreen {
    id_str: const u8[:] = "onboarding-brand",
    domain: u8[..128] = [],
    names: u8[..80][..16] = [],
    explicit_names: bool = false,
    email: u8[..128] = [],
    product: u8[..64] = [],
    layout: kui::AppShellLayout = kui::AppShellLayout.Inset,
    step: i64 = 2,
    steps: i64 = 4,
    show_back: bool = true,
    auto_focus: bool = false,
    did_auto_focus: bool = false,
    auto_type: u8[..128] = [],
    auto_type_halted: bool = false,
    auto_type_index: i64 = 0,
    has_brand_color: bool = false,
    brand_color: kgpui::Hsla = kgpui::Hsla { .. },
    has_swatch_hex: bool = false,
    brand_swatch_hex: u32 = 0,
    show_color_swatches: bool = false,
    palette_open: bool = false,
    custom_hex_open: bool = false,
    specimen_mode: BrandSpecimenMode = BrandSpecimenMode.Card,
    error_kind: BrandErrorKind = BrandErrorKind.None,
    last_error_kind: BrandErrorKind = BrandErrorKind.None,
    loading: bool = false,
    empty: bool = false,
    name_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineSingle, .. },
    hex_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineSingle, .. },
    opened_at: f64 = -1.0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    toast_message: u8[..128] = [],
    events: OnboardingBrandEvent[..16] = [],
}

fn new(id_name: const u8[:] = "onboarding-brand") -> OnboardingBrandScreen {
    var s = OnboardingBrandScreen {
        id_str: id_name,
        domain: buf128("northwind.com"),
        email: buf128("alex@northwind.com"),
        product: buf64("Lumen"),
        layout: kui::AppShellLayout.Inset,
        step: 2,
        steps: 4,
        show_back: true,
        name_editor: kui::editor_new(str(id_name, "-name-ed"), kui::InputMode.InlineSingle, "Add a short form"),
        hex_editor: kui::editor_new(str(id_name, "-hex-ed"), kui::InputMode.InlineSingle, "#RRGGBB"),
        ..
    };
    s.names.push(extract_brand_name("northwind.com"));
    s
}

fn with_domain(s_in: OnboardingBrandScreen, domain: const u8[:]) -> OnboardingBrandScreen {
    var s = s_in;
    s.domain = buf128(domain);
    if !s.explicit_names {
        s.names.resize(0);
        s.names.push(extract_brand_name(s.domain));
    }
    s
}

fn with_default_names(s_in: OnboardingBrandScreen, default_names: const (const u8[:])[:]) -> OnboardingBrandScreen {
    var s = s_in;
    s.explicit_names = true;
    s.names.resize(0);
    for i in 0..default_names.len {
        let item = default_names[i];
        let lo, hi = trim_ws_bounds(item);
        if hi > lo && s.names.len < MAX_BRAND_NAMES {
            s.names.push(buf80(item));
        }
    }
    s
}

fn with_email(s_in: OnboardingBrandScreen, email: const u8[:]) -> OnboardingBrandScreen {
    var s = s_in;
    s.email = buf128(email);
    s
}

fn with_product(s_in: OnboardingBrandScreen, product: const u8[:]) -> OnboardingBrandScreen {
    var s = s_in;
    s.product = buf64(product);
    s
}

fn with_layout(s_in: OnboardingBrandScreen, layout: kui::AppShellLayout) -> OnboardingBrandScreen {
    var s = s_in;
    s.layout = layout;
    s
}

fn with_step(s_in: OnboardingBrandScreen, step: i64, steps: i64) -> OnboardingBrandScreen {
    var s = s_in;
    s.step = max(1, step);
    s.steps = max(s.step, steps);
    s
}

fn with_show_back(s_in: OnboardingBrandScreen, show: bool) -> OnboardingBrandScreen {
    var s = s_in;
    s.show_back = show;
    s
}

fn with_auto_focus(s_in: OnboardingBrandScreen, auto_focus: bool) -> OnboardingBrandScreen {
    var s = s_in;
    s.auto_focus = auto_focus;
    s
}

fn with_auto_type(s_in: OnboardingBrandScreen, text: const u8[:]) -> OnboardingBrandScreen {
    var s = s_in;
    s.auto_type = buf128(text);
    s.auto_type_halted = false;
    s.auto_type_index = 0;
    s
}

fn with_brand_color(s_in: OnboardingBrandScreen, color: kgpui::Hsla) -> OnboardingBrandScreen {
    var s = s_in;
    s.has_brand_color = true;
    s.brand_color = color;
    s
}

fn with_color_swatches(s_in: OnboardingBrandScreen, enabled: bool) -> OnboardingBrandScreen {
    var s = s_in;
    s.show_color_swatches = enabled;
    s.palette_open = enabled;
    s
}

fn with_loading(s_in: OnboardingBrandScreen, loading: bool) -> OnboardingBrandScreen {
    var s = s_in;
    s.loading = loading;
    s
}

fn with_empty(s_in: OnboardingBrandScreen, empty: bool) -> OnboardingBrandScreen {
    var s = s_in;
    s.empty = empty;
    s
}

fn names_count(s: const OnboardingBrandScreen&) -> i64 {
    s.names.len
}

fn name_at(s: const OnboardingBrandScreen&, idx: i64) -> const u8[:] {
    if idx >= 0 && idx < s.names.len { return s.names[idx]; }
    ""
}

fn primary_name(s: const OnboardingBrandScreen&) -> const u8[:], bool {
    if s.names.len > 0 { return s.names[0], true; }
    return "", false;
}

fn is_loading(s: const OnboardingBrandScreen&) -> bool {
    s.loading
}

fn set_loading(s: OnboardingBrandScreen&, loading: bool) {
    s.loading = loading;
}

fn is_empty(s: const OnboardingBrandScreen&) -> bool {
    s.empty
}

fn set_empty(s: OnboardingBrandScreen&, empty: bool) {
    s.empty = empty;
}

fn emit_event(s: OnboardingBrandScreen&, ev: OnboardingBrandEvent) {
    if s.events.len < 16 {
        s.events.push(ev);
    } else {
        for i in 0..15 { s.events[i] = s.events[i + 1]; }
        s.events[15] = ev;
    }
}

fn clear_events(s: OnboardingBrandScreen&) {
    s.events.resize(0);
}

fn show_toast(s: OnboardingBrandScreen&, msg: const u8[:]) {
    s.toast_message = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn set_brand_swatch(s: OnboardingBrandScreen&, has_color: bool, hex: u32) {
    if has_color {
        s.has_brand_color = true;
        s.brand_color = kui_ui::rgb(hex);
        s.has_swatch_hex = true;
        s.brand_swatch_hex = hex;
        s.hex_editor.set_text(format_hex_upper(hex));
    } else {
        s.has_brand_color = false;
        s.has_swatch_hex = false;
        s.brand_swatch_hex = 0;
        s.hex_editor.set_text("");
    }
    if s.error_kind == BrandErrorKind.InvalidHex {
        s.error_kind = BrandErrorKind.None;
    }
    s.emit_event(OnboardingBrandEvent.BrandColorChanged { has_color: has_color, hex: if has_color { hex } else { 0 } });
}

fn apply_custom_hex(s: OnboardingBrandScreen&) -> bool {
    let hex, ok = parse_hex_color(s.hex_editor.value);
    if !ok {
        s.error_kind = BrandErrorKind.InvalidHex;
        s.last_error_kind = BrandErrorKind.InvalidHex;
        return false;
    }
    s.set_brand_swatch(true, hex);
    true
}

// Add one or more comma-separated (ASCII `,` or fullwidth `，`) company names or short forms.
// Returns true if at least one new chip was appended.
fn add_name(s: OnboardingBrandScreen&, raw: const u8[:]) -> bool {
    var added = false;
    s.error_kind = BrandErrorKind.None;

    var pos: i64 = 0;
    var seg_start: i64 = 0;
    while pos <= raw.len {
        let dlen = if pos < raw.len { is_comma_delimiter(raw, pos) } else { 1 };
        if pos == raw.len || dlen > 0 {
            let part = trim_ws_buf80(raw[seg_start..pos]);
            if part.len > 0 {
                var dup = false;
                for ci in 0..s.names.len {
                    if eq_ci(s.names[ci], part) { dup = true; break; }
                }
                if dup {
                    s.error_kind = BrandErrorKind.AlreadyAdded;
                    s.last_error_kind = BrandErrorKind.AlreadyAdded;
                } else if s.names.len < MAX_BRAND_NAMES {
                    s.names.push(part);
                    added = true;
                }
            }
            pos += dlen;
            seg_start = pos;
        } else {
            pos += 1;
        }
    }

    if added {
        s.error_kind = BrandErrorKind.None;
        s.emit_event(OnboardingBrandEvent.Change { names: clone_names(s.names) });
    }
    added
}

// Remove the company name chip at `idx`.
fn remove_name(s: OnboardingBrandScreen&, idx: i64) -> bool {
    if idx < 0 || idx >= s.names.len { return false; }
    for sh in idx..(s.names.len - 1) {
        s.names[sh] = s.names[sh + 1];
    }
    s.names.resize(s.names.len - 1);
    s.error_kind = BrandErrorKind.None;
    s.emit_event(OnboardingBrandEvent.Change { names: clone_names(s.names) });
    true
}

// Validate and emit Continue when at least one name is present.
fn submit(s: OnboardingBrandScreen&) -> bool {
    if s.names.len == 0 {
        s.error_kind = BrandErrorKind.EmptyContinue;
        s.last_error_kind = BrandErrorKind.EmptyContinue;
        return false;
    }
    s.error_kind = BrandErrorKind.None;
    s.emit_event(OnboardingBrandEvent.Continue { names: clone_names(s.names) });
    true
}

fn commit_editor(s: OnboardingBrandScreen&) -> bool {
    let lo, hi = trim_ws_bounds(s.name_editor.value);
    if hi <= lo { return false; }
    var raw_copy: u8[..256] = [];
    raw_copy.append(s.name_editor.value);
    let added = s.add_name(raw_copy);
    if added {
        s.name_editor.set_text("");
    }
    added
}

fn continue_from_ui(s: OnboardingBrandScreen&, ui: const kui_ui::Ui&) -> bool {
    let lo, hi = trim_ws_bounds(s.name_editor.value);
    if hi > lo {
        var pending: u8[..256] = [];
        pending.append(s.name_editor.value[lo..hi]);
        let _ = s.add_name(pending);
        s.name_editor.set_text("");
    }
    let ok = s.submit();
    if ok {
        s.show_toast(kui::tr(ui, "Brand identity saved — continuing to tone setup", "品牌信息已保存，正在进入语气设置"));
    }
    ok
}

fn placeholder_text(s: const OnboardingBrandScreen&, ui: const kui_ui::Ui&) -> u8[..80] {
    if s.names.len == 0 {
        return extract_brand_name(s.domain);
    }
    buf80(kui::tr(ui, "Add a short form", "添加简称"))
}

// --- Deterministic ElementId Helpers ---

fn mode_tab_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "mode"), idx)
}

fn pv_tab_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "pv-tab"), idx)
}

fn rm_chip_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "rm-chip"), idx)
}

fn swatch_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "swatch"), idx)
}

fn preset_hex_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(base, "preset-hex"), idx)
}

// --- Shared Skeleton & Pixel-Mark Primitives ---

fn sk_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(4.0).bg(bg)
}

fn sk_sq(ui: kui_ui::Ui&, side: f32, rad: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).size(side).flex_none().rounded(rad).bg(bg)
}

fn sk_sq_rect(ui: kui_ui::Ui&, w_px: f32, h_px: f32, rad: f32, bg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(rad).bg(bg)
}

fn obw_agent_mark(ui: kui_ui::Ui&, seed: const u8[:], color: kgpui::Hsla) -> kui_ui::El {
    let cells = kui::agent_pixel_cells(seed);
    var grid = kui_ui::div(ui)
        .size(16.0)
        .flex_none()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(1.5);
    for r in 0..3 {
        var row_el = kui_ui::div(ui).flex_row().items_center().gap(1.5);
        for c in 0..3 {
            let on = cells[r * 3 + c];
            row_el = row_el.child(
                kui_ui::div(ui)
                    .size(3.0)
                    .rounded(0.75)
                    .bg(if on { color } else { kgpui::transparent_black() })
            );
        }
        grid = grid.child(row_el);
    }
    grid
}

// --- Extracted Loop-Item Builders (compiler-safe, zero closure/loop capture hazards) ---

fn render_side_nav_group(ui: kui_ui::Ui&, group_idx: i64, compact_side: bool, pal: ObwTokens) -> kui_ui::El {
    var nav = kui_ui::div(ui).flex_col().gap(12.0);
    if compact_side {
        nav = nav.items_center();
    } else {
        nav = nav.px_pad(4.0).child(sk_bar(ui, 30.0, 6.0, pal.sk));
    }
    let off = SIDE_NAV_OFFSETS[group_idx];
    let cnt = SIDE_NAV_COUNTS[group_idx];
    for item_i in 0..cnt {
        var row = kui_ui::div(ui).flex_row().items_center().gap(10.0)
            .child(sk_sq(ui, 10.0, 3.0, pal.sk));
        if !compact_side {
            row = row.child(sk_bar(ui, SIDE_NAV_WIDTHS[off + item_i], 8.0, pal.sk));
        }
        nav = nav.child(row);
    }
    nav
}

fn render_alias_pill(ui: kui_ui::Ui&, label: const u8[:], tag_bg: kgpui::Hsla, tag_fg: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui)
        .max_w(140.0)
        .h(18.0)
        .px_pad(6.0)
        .rounded(5.0)
        .bg(tag_bg)
        .flex_row()
        .items_center()
        .truncate()
        .child(
            kui_ui::text_el(ui, label)
                .text_size(11.0)
                .font_medium()
                .text_color(tag_fg)
                .whitespace_nowrap()
                .truncate()
        )
}

fn render_kpi_card(ui: kui_ui::Ui&, idx: i64, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(82.0)
        .p(16.0)
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .flex_col()
        .gap(14.0)
        .child(sk_bar(ui, KPI_LABEL_WIDTHS[idx], 8.0, pal.sk))
        .child(sk_sq_rect(ui, 44.0, 16.0, 5.0, pal.sk))
}

fn render_chart_bar(ui: kui_ui::Ui&, idx: i64, max_bar_h: f32, bar_fill: kgpui::Hsla) -> kui_ui::El {
    let h_px = round(CHART_BAR_PCTS[idx] * max_bar_h);
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(h_px)
        .rounded_tl(3.0)
        .rounded_tr(3.0)
        .bg(bar_fill)
}

fn render_table_cell(ui: kui_ui::Ui&, has_width: bool, w_px: f32, centered: bool, pal: ObwTokens, inner: kui_ui::El) -> kui_ui::El {
    var cell = kui_ui::div(ui).h_full().flex_row().items_center().child(inner);
    if has_width {
        cell = cell.w(w_px).flex_none().border_r_1().border_color(pal.line);
    } else {
        cell = cell.flex_1().min_w_0();
    }
    if centered {
        return cell.justify_center();
    }
    cell.px_pad(12.0)
}

fn render_knowledge_skel_row(ui: kui_ui::Ui&, idx: i64, pal: ObwTokens) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().h(34.0).flex_row();
    if idx < 4 {
        row = row.border_b_1().border_color(pal.line);
    }
    let c1 = kui_ui::div(ui).flex_row().items_center().gap(8.0)
        .child(sk_sq(ui, 10.0, 3.0, pal.sk))
        .child(sk_bar(ui, 104.0, 8.0, pal.sk));
    let c2 = kui_ui::div(ui).flex_row().items_center().gap(8.0)
        .child(sk_sq(ui, 10.0, 3.0, pal.sk))
        .child(sk_bar(ui, 52.0, 8.0, pal.sk));
    let c3 = kui_ui::div(ui).flex_row().items_center().gap(8.0)
        .child(sk_sq(ui, 10.0, 3.0, pal.sk))
        .child(sk_bar(ui, 104.0, 8.0, pal.sk));
    row
        .child(render_table_cell(ui, true, 44.0, true, pal, sk_bar(ui, 10.0, 8.0, pal.sk)))
        .child(render_table_cell(ui, true, 200.0, false, pal, c1))
        .child(render_table_cell(ui, true, 120.0, false, pal, c2))
        .child(render_table_cell(ui, false, 0.0, false, pal, c3))
}

fn render_brand_chip(ui: kui_ui::Ui&, base: u64, idx: i64, chip_text: const u8[:], pal: ObwTokens) -> kui_ui::El {
    let rm_id = rm_chip_eid(base, idx);
    let rm_hov = ui.is_hovered(rm_id);
    let rm_aria = str(kui::tr(ui, "Remove", "移除"), " ", chip_text);
    kui_ui::div(ui)
        .h(26.0)
        .pl(9.0)
        .pr(4.0)
        .rounded(7.0)
        .bg(pal.card)
        .border_1()
        .border_color(pal.line)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .max_w(220.0)
                .truncate()
                .child(
                    kui_ui::text_el(ui, chip_text)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(pal.ink)
                        .whitespace_nowrap()
                        .truncate()
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(rm_id)
                .role(kgpui::Role.Button)
                .aria_label(rm_aria)
                .tab_index(0)
                .ml(-2.0)
                .size(18.0)
                .rounded(4.0)
                .bg(if rm_hov { pal.line } else { kgpui::transparent_black() })
                .cursor_pointer()
                .focus_ring(pal.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, if rm_hov { pal.ink } else { pal.faint }))
        )
}

fn render_mode_tab(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    active_idx: i64,
    pill_ready: bool,
    pal: ObwTokens,
) -> kui_ui::El {
    let mode = specimen_mode_from_index(idx);
    let tab_id = mode_tab_eid(base, idx);
    let checked = idx == active_idx;
    let hov = ui.is_hovered(tab_id);
    let lbl = specimen_mode_label(ui, mode);
    var tab = kui_ui::div(ui)
        .id_u64(tab_id)
        .role(kgpui::Role.Tab)
        .aria_label(lbl)
        .selected(checked)
        .tab_index(0)
        .relative()
        .h(24.0)
        .px_pad(9.0)
        .rounded(6.0)
        .cursor_pointer()
        .focus_ring(pal.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .whitespace_nowrap()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(12.0)
                .font_medium()
                .text_color(if checked || hov { pal.ink } else { pal.muted })
                .whitespace_nowrap()
        );
    if checked && !pill_ready {
        tab = tab.bg(pal.card).border_1().border_color(pal.line);
        if !pal.dark { tab = tab.shadow_sm(); }
    }
    tab
}

fn render_preview_tab(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    active_idx: i64,
    pill_ready: bool,
    mono_bg: kgpui::Hsla,
    pal: ObwTokens,
) -> kui_ui::El {
    let mode = specimen_mode_from_index(idx);
    let tab_id = pv_tab_eid(base, idx);
    let on = idx == active_idx;
    let hov = ui.is_hovered(tab_id);
    let lbl = specimen_mode_label(ui, mode);
    var tab = kui_ui::div(ui)
        .id_u64(tab_id)
        .role(kgpui::Role.Tab)
        .aria_label(lbl)
        .selected(on)
        .tab_index(0)
        .relative()
        .h(28.0)
        .pl(10.0)
        .pr(12.0)
        .rounded(7.0)
        .cursor_pointer()
        .focus_ring(pal.focus)
        .flex_row()
        .items_center()
        .gap(7.0)
        .whitespace_nowrap()
        .child(kui_ui::div(ui).size(7.0).rounded_full().bg(if on { mono_bg } else { pal.sk }))
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(12.0)
                .font_weight(if on { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if on { pal.ink } else { pal.muted })
                .whitespace_nowrap()
        );
    if !on {
        tab = tab.border_1().border_color(if hov { pal.line_firm } else { pal.line });
    } else if !pill_ready {
        tab = tab.bg(pal.side).border_1().border_color(pal.line_firm);
    }
    tab
}

fn render_swatch_dot(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    has_swatch_hex: bool,
    active_hex: u32,
    pal: ObwTokens,
) -> kui_ui::El {
    let sw_id = swatch_eid(base, idx);
    let hex = BRAND_SWATCH_HEXES[idx];
    let active = has_swatch_hex && active_hex == hex;
    kui_ui::div(ui)
        .id_u64(sw_id)
        .role(kgpui::Role.RadioButton)
        .aria_label(BRAND_SWATCH_NAMES[idx])
        .checked(active)
        .tab_index(0)
        .size(18.0)
        .rounded_full()
        .bg(kui_ui::rgb(hex))
        .border_2()
        .border_color(if active { pal.focus } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(pal.focus)
}

fn render_preset_hex_btn(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    has_swatch_hex: bool,
    active_hex: u32,
    pal: ObwTokens,
) -> kui_ui::El {
    let pid = preset_hex_eid(base, idx);
    let hex = HEX_PRESETS[idx];
    let code = HEX_PRESET_CODES[idx];
    let active = has_swatch_hex && active_hex == hex;
    let hov = ui.is_hovered(pid);
    kui_ui::div(ui)
        .id_u64(pid)
        .role(kgpui::Role.Button)
        .aria_label(code)
        .tab_index(0)
        .h(20.0)
        .px_pad(6.0)
        .rounded(5.0)
        .border_1()
        .border_color(if active { pal.focus } else if hov { pal.line_firm } else { pal.line })
        .cursor_pointer()
        .focus_ring(pal.focus)
        .flex_row()
        .items_center()
        .gap(4.0)
        .whitespace_nowrap()
        .child(kui_ui::div(ui).size(8.0).rounded_full().bg(kui_ui::rgb(hex)))
        .child(kui_ui::text_el(ui, code).text_size(11.0).text_color(pal.muted).whitespace_nowrap())
}

// --- Dashboard Preview Section Builders ---

fn render_body_top_bar(ui: kui_ui::Ui&, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .flex_none()
        .px_pad(16.0)
        .border_b_1()
        .border_color(pal.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 14.0, pal.faint))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Overview", "概览"))
                        .text_size(13.0)
                        .font_medium()
                        .text_color(pal.muted)
                        .whitespace_nowrap()
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .size(28.0)
                        .rounded(6.0)
                        .bg(pal.side)
                        .border_1()
                        .border_color(pal.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Thread, 14.0, pal.faint))
                )
                .child(
                    kui_ui::div(ui)
                        .size(28.0)
                        .rounded(6.0)
                        .bg(pal.side)
                        .border_1()
                        .border_color(pal.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_svg(ui, HELP_CIRCLE_SVG, 14.0, 24.0, pal.faint))
                )
        )
}

fn render_skeleton_kpis(ui: kui_ui::Ui&, pal: ObwTokens) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().flex_row().gap(12.0);
    for idx in 0..3 {
        row = row.child(render_kpi_card(ui, idx, pal));
    }
    row
}

fn render_section(ui: kui_ui::Ui&, title: const u8[:], card: kui_ui::El, pal: ObwTokens) -> kui_ui::El {
    let title_el = if title.len > 0 {
        kui_ui::text_el(ui, title)
            .text_size(14.0)
            .line_height(14.0)
            .font_medium()
            .text_color(pal.ink)
    } else {
        sk_bar(ui, 68.0, 10.0, pal.sk)
    };
    let head = kui_ui::div(ui)
        .min_h(28.0)
        .flex_col()
        .gap(8.0)
        .child(title_el)
        .child(sk_bar(ui, 246.0, 8.0, pal.sk));
    kui_ui::div(ui).w_full().flex_col().gap(14.0).child(head).child(card)
}

fn render_conversations_chart(ui: kui_ui::Ui&, bar_fill: kgpui::Hsla, pal: ObwTokens) -> kui_ui::El {
    let max_bar_h: f32 = 176.0;
    var plot_bars = kui_ui::div(ui)
        .relative()
        .flex_1()
        .min_w_0()
        .h_full()
        .pb(4.0)
        .flex_row()
        .items_end()
        .gap(6.0);
    for hi in 0..4 {
        plot_bars = plot_bars.child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .right(0.0)
                .top(CHART_HAIRLINE_FRACS[hi] * max_bar_h)
                .h(1.0)
                .bg(pal.line)
        );
    }
    for bi in 0..28 {
        plot_bars = plot_bars.child(render_chart_bar(ui, bi, max_bar_h, bar_fill));
    }

    var y_ticks = kui_ui::div(ui)
        .h_full()
        .pb(4.0)
        .flex_col()
        .justify_between();
    for _ in 0..5 {
        y_ticks = y_ticks.child(sk_bar(ui, 26.0, 8.0, pal.sk));
    }

    kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(36.0)
                .px_pad(14.0)
                .border_b_1()
                .border_color(pal.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                .child(sk_bar(ui, 88.0, 8.0, pal.sk))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(210.0)
                .pt(14.0)
                .pb(12.0)
                .px_pad(14.0)
                .flex_row()
                .gap(14.0)
                .child(y_ticks)
                .child(plot_bars)
        )
}

fn render_knowledge_table(
    ui: kui_ui::Ui&,
    domain: const u8[:],
    domain_initial: const u8[:],
    mono_bg: kgpui::Hsla,
    mono_fg: kgpui::Hsla,
    pal: ObwTokens,
) -> kui_ui::El {
    let header = kui_ui::div(ui)
        .w_full()
        .h(36.0)
        .bg(pal.side)
        .border_b_1()
        .border_color(pal.line)
        .flex_row()
        .child(render_table_cell(ui, true, 44.0, true, pal, sk_bar(ui, 10.0, 8.0, pal.sk)))
        .child(render_table_cell(ui, true, 200.0, false, pal, sk_bar(ui, 56.0, 8.0, pal.sk)))
        .child(render_table_cell(ui, true, 120.0, false, pal, sk_bar(ui, 40.0, 8.0, pal.sk)))
        .child(render_table_cell(ui, false, 0.0, false, pal, sk_bar(ui, 72.0, 8.0, pal.sk)));

    let src_cell = kui_ui::div(ui)
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .size(15.0)
                .flex_none()
                .rounded(4.0)
                .bg(mono_bg)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, domain_initial)
                        .text_size(9.0)
                        .font_medium()
                        .text_color(mono_fg)
                )
        )
        .child(
            kui_ui::text_el(ui, domain)
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .font_medium()
                .text_color(pal.ink)
                .whitespace_nowrap()
        );

    let learning_badge = kui_ui::div(ui)
        .h(18.0)
        .px_pad(6.0)
        .rounded(5.0)
        .bg(pal.blue.opacity(0.10))
        .flex_row()
        .items_center()
        .whitespace_nowrap()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Learning", "学习中"))
                .text_size(11.0)
                .font_medium()
                .text_color(pal.blue)
                .whitespace_nowrap()
        );

    let last_col = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(sk_sq(ui, 10.0, 3.0, pal.sk))
        .child(sk_bar(ui, 104.0, 8.0, pal.sk));

    let first_row = kui_ui::div(ui)
        .w_full()
        .h(34.0)
        .border_b_1()
        .border_color(pal.line)
        .flex_row()
        .child(render_table_cell(ui, true, 44.0, true, pal, sk_bar(ui, 10.0, 8.0, pal.sk)))
        .child(render_table_cell(ui, true, 200.0, false, pal, src_cell))
        .child(render_table_cell(ui, true, 120.0, false, pal, learning_badge))
        .child(render_table_cell(ui, false, 0.0, false, pal, last_col));

    var tbl = kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(first_row);

    for idx in 0..5 {
        tbl = tbl.child(render_knowledge_skel_row(ui, idx, pal));
    }
    tbl
}

// --- Top Bar & Footer ---

fn render_top_bar(
    s: const OnboardingBrandScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    pal: ObwTokens,
) -> kui_ui::El {
    let back_id = kui_ui::eid_child(base, "back");
    let logout_id = kui_ui::eid_child(base, "logout");
    let back_hov = ui.is_hovered(back_id);
    let logout_hov = ui.is_hovered(logout_id);

    var left_grp = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .mr(4.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_svg(ui, LUMEN_MARK_SVG, 20.0, 24.0, pal.dark_fill))
        );

    if s.show_back {
        let back_lbl = kui::tr(ui, "Back", "返回");
        left_grp = left_grp.child(
            kui_ui::div(ui)
                .id_u64(back_id)
                .role(kgpui::Role.Button)
                .aria_label(back_lbl)
                .tab_index(0)
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .rounded(6.0)
                .bg(pal.card)
                .border_1()
                .border_color(if back_hov { pal.line_firm } else { pal.line })
                .cursor_pointer()
                .focus_ring(pal.focus)
                .flex_row()
                .items_center()
                .gap(6.0)
                .whitespace_nowrap()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowLeft, 14.0, pal.faint))
                .child(
                    kui_ui::text_el(ui, back_lbl)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(pal.ink)
                        .whitespace_nowrap()
                )
        );
    }

    var right_grp = kui_ui::div(ui).flex_row().items_center().gap(12.0);
    if !narrow {
        right_grp = right_grp.child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(4.0)
                .whitespace_nowrap()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Logged in as", "当前登录"))
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(pal.faint)
                        .whitespace_nowrap()
                )
                .child(
                    kui_ui::text_el(ui, s.email)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(pal.muted)
                        .whitespace_nowrap()
                )
        );
    }

    let logout_lbl = kui::tr(ui, "Log out", "退出登录");
    right_grp = right_grp.child(
        kui_ui::div(ui)
            .id_u64(logout_id)
            .role(kgpui::Role.Button)
            .aria_label(logout_lbl)
            .tab_index(0)
            .h(28.0)
            .pl(8.0)
            .pr(10.0)
            .rounded(6.0)
            .bg(pal.card)
            .border_1()
            .border_color(if logout_hov { pal.line_firm } else { pal.line })
            .cursor_pointer()
            .focus_ring(pal.focus)
            .flex_row()
            .items_center()
            .gap(6.0)
            .whitespace_nowrap()
            .child(kui::pro_svg(ui, LOGOUT_SVG, 14.0, 24.0, pal.faint))
            .child(
                kui_ui::text_el(ui, logout_lbl)
                    .text_size(13.0)
                    .font_medium()
                    .text_color(pal.ink)
                    .whitespace_nowrap()
            )
    );

    kui_ui::div(ui)
        .w_full()
        .h(56.0)
        .flex_none()
        .pl(if narrow { 16.0 } else { 24.0 })
        .pr(if narrow { 16.0 } else { 20.0 })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(left_grp)
        .child(right_grp)
}

fn render_footer(
    s: const OnboardingBrandScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    pal: ObwTokens,
) -> kui_ui::El {
    let terms_id = kui_ui::eid_child(base, "terms");
    let privacy_id = kui_ui::eid_child(base, "privacy");
    let t_hov = ui.is_hovered(terms_id);
    let p_hov = ui.is_hovered(privacy_id);
    let t_fv = ui.is_focus_visible(terms_id);
    let p_fv = ui.is_focus_visible(privacy_id);
    let terms_lbl = kui::tr(ui, "Terms", "条款");
    let priv_lbl = kui::tr(ui, "Privacy", "隐私");

    kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .flex_none()
        .px_pad(if narrow { 20.0 } else { 24.0 })
        .flex_row()
        .items_center()
        .gap(16.0)
        .whitespace_nowrap()
        .child(
            kui_ui::text_el(ui, str("© 2026 ", s.product))
                .text_size(12.0)
                .line_height(16.0)
                .text_color(pal.faint)
                .whitespace_nowrap()
        )
        .child(
            kui_ui::div(ui)
                .id_u64(terms_id)
                .role(kgpui::Role.Button)
                .aria_label(terms_lbl)
                .tab_index(0)
                .cursor_pointer()
                .focus_ring(pal.focus)
                .child(
                    kui_ui::text_el(ui, terms_lbl)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(if t_fv { pal.ink } else if t_hov { pal.muted } else { pal.faint })
                        .whitespace_nowrap()
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(privacy_id)
                .role(kgpui::Role.Button)
                .aria_label(priv_lbl)
                .tab_index(0)
                .cursor_pointer()
                .focus_ring(pal.focus)
                .child(
                    kui_ui::text_el(ui, priv_lbl)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(if p_fv { pal.ink } else if p_hov { pal.muted } else { pal.faint })
                        .whitespace_nowrap()
                )
        )
}

// --- Right-Hand Live Dashboard Preview ---

fn render_dashboard_preview(
    s: const OnboardingBrandScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    preview_w: f32,
    compact_side: bool,
    offset_y: f32,
    pal: ObwTokens,
) -> kui_ui::El {
    let is_flat = s.layout == kui::AppShellLayout.Flat;
    let is_zh = kui::tr(ui, "en", "zh") == "zh";
    let trimmed_input = trim_ws_buf80(s.name_editor.value);

    // Effective primary: first committed chip, else live trimmed input, else NONE (shows skeleton!).
    var has_primary = false;
    var effective_primary: u8[..80] = [];
    if s.names.len > 0 {
        has_primary = true;
        effective_primary = s.names[0];
    } else if trimmed_input.len > 0 {
        has_primary = true;
        effective_primary = trimmed_input;
    }

    // Aliases: committed chips [1..] PLUS live draft alias preview when primary exists and draft is unique.
    var aliases: u8[..80][..16] = [];
    for ai in 1..s.names.len {
        if aliases.len < MAX_BRAND_NAMES { aliases.push(s.names[ai]); }
    }
    if s.names.len > 0 && trimmed_input.len > 0 {
        var dup = false;
        for ci in 0..s.names.len {
            if eq_ci(s.names[ci], trimmed_input) { dup = true; break; }
        }
        if !dup && aliases.len < MAX_BRAND_NAMES {
            aliases.push(trimmed_input);
        }
    }

    let mono_bg = if s.has_brand_color { s.brand_color } else { pal.dark_fill };
    let mono_fg = if s.has_brand_color { kui_ui::rgb(0xffffff) } else { pal.on_dark };
    let mark_color = if s.has_brand_color { s.brand_color } else { pal.mark };
    let bar_fill = if s.has_brand_color {
        s.brand_color.opacity(if pal.dark { 0.30 } else { 0.22 })
    } else {
        pal.sk
    };

    // Stable transition keys matching Rust ws_tx_key and specimen_tx_key
    var ws_key_h = kui_ui::eid_hash(if s.names.len > 0 { s.names[0] } else { "none" });
    ws_key_h = kui_ui::eid_index(ws_key_h, if s.has_swatch_hex { s.brand_swatch_hex } else { -1 });
    var spec_key_h = kui_ui::eid_index(ws_key_h, specimen_mode_index(s.specimen_mode));
    for ni in 0..s.names.len {
        spec_key_h = kui_ui::eid_child(spec_key_h, s.names[ni]);
    }

    // Sidebar workspace row
    var ws_row = kui_ui::div(ui).h(32.0).rounded(8.0).flex_row().items_center();
    if compact_side {
        ws_row = ws_row.justify_center();
    } else {
        ws_row = ws_row.ml(-4.0).mr(-4.0).px_pad(8.0).gap(8.0);
    }
    if has_primary {
        let ws_init = initial_char_buf(effective_primary);
        ws_row = ws_row.child(
            kui_ui::div(ui)
                .size(16.0)
                .flex_none()
                .rounded(4.0)
                .bg(mono_bg)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, ws_init)
                        .text_size(10.0)
                        .font_medium()
                        .text_color(mono_fg)
                )
        );
        if !compact_side {
            ws_row = ws_row
                .child(
                    kui_ui::text_el(ui, effective_primary)
                        .min_w_0()
                        .truncate()
                        .text_size(13.0)
                        .font_medium()
                        .text_color(pal.ink)
                        .whitespace_nowrap()
                )
                .child(kui_ui::div(ui).size(4.0).flex_none().rounded_full().bg(pal.faint.opacity(0.6)));
        }
    } else {
        ws_row = ws_row.child(sk_sq(ui, 16.0, 4.0, pal.sk));
        if !compact_side {
            ws_row = ws_row
                .child(sk_bar(ui, 64.0, 8.0, pal.sk))
                .child(kui_ui::div(ui).size(4.0).flex_none().rounded_full().bg(pal.faint.opacity(0.6)));
        }
    }

    var side = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "pv-side"))
        .w(if compact_side { 52.0 } else { 232.0 })
        .flex_none()
        .py_pad(10.0)
        .px_pad(if compact_side { 8.0 } else { 12.0 })
        .flex_col()
        .gap(22.0)
        .child(kui::pro_view_transition(
            ui,
            kui_ui::eid_child(base, "brand-ws-tx"),
            ws_key_h as i64,
            ws_row,
        ));
    if is_flat {
        side = side.bg(pal.side).border_r_1().border_color(pal.line);
    }
    for gi in 0..7 {
        side = side.child(render_side_nav_group(ui, gi, compact_side, pal));
    }

    // Alias row (`Also answers to` + up to 3 alias pills + `+extra` overflow pill, or skeleton)
    let tag_bg = if s.has_brand_color { s.brand_color.opacity(0.12) } else { pal.blue.opacity(0.10) };
    let tag_fg = if s.has_brand_color { s.brand_color } else { pal.blue };
    var aka_row = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(6.0);
    if aliases.len > 0 {
        aka_row = aka_row.child(
            kui_ui::div(ui)
                .mr(2.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Also answers to", "同时响应简称"))
                        .text_size(12.0)
                        .text_color(pal.faint)
                        .whitespace_nowrap()
                )
        );
        let shown_n = min(aliases.len, 3);
        for ai in 0..shown_n {
            aka_row = aka_row.child(render_alias_pill(ui, aliases[ai], tag_bg, tag_fg));
        }
        let extra = aliases.len - 3;
        if extra > 0 {
            aka_row = aka_row.child(
                kui_ui::div(ui)
                    .h(18.0)
                    .px_pad(6.0)
                    .rounded(5.0)
                    .bg(pal.line)
                    .flex_row()
                    .items_center()
                    .whitespace_nowrap()
                    .child(
                        kui_ui::text_el(ui, str("+", extra))
                            .text_size(11.0)
                            .font_medium()
                            .text_color(pal.muted)
                            .whitespace_nowrap()
                    )
            );
        }
    } else {
        aka_row = aka_row
            .child(sk_bar(ui, 88.0, 8.0, pal.sk))
            .child(sk_sq_rect(ui, 56.0, 16.0, 5.0, pal.sk));
    }

    // Specimen card (`h(168) p(16)`, Card / Chat / Email)
    let fallback_brand = extract_brand_name(s.domain);
    let brand_display: const u8[:] = if has_primary { effective_primary } else { fallback_brand };
    let assistant_lbl = str(effective_primary, " ", kui::tr(ui, "Assistant", "助手"));
    let agent_seed: const u8[:] = if has_primary { assistant_lbl } else { "Northwind Assistant" };

    var specimen_card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "pv-specimen"))
        .w_full()
        .h(168.0)
        .p(16.0)
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .flex_col();

    match s.specimen_mode {
        Card => {
            let name_el = if has_primary {
                kui_ui::text_el(ui, assistant_lbl)
                    .min_w_0()
                    .truncate()
                    .text_size(13.0)
                    .font_medium()
                    .text_color(pal.ink)
                    .whitespace_nowrap()
            } else {
                sk_bar(ui, 120.0, 8.0, pal.sk)
            };
            let greeting_inner = if has_primary {
                kui_ui::text_el(
                    ui,
                    str("Hi, I'm the ", effective_primary, " assistant – ask me anything about our products, plans or your account."),
                )
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(pal.ink)
            } else {
                kui_ui::div(ui)
                    .flex_col()
                    .gap(8.0)
                    .child(sk_bar(ui, 280.0, 8.0, pal.sk))
                    .child(sk_bar(ui, 196.0, 8.0, pal.sk))
            };
            specimen_card = specimen_card
                .gap(14.0)
                .child(
                    kui_ui::div(ui)
                        .h(28.0)
                        .max_w(420.0)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(obw_agent_mark(ui, agent_seed, mark_color))
                        .child(name_el)
                        .child(
                            kui_ui::div(ui)
                                .ml(2.0)
                                .h(18.0)
                                .px_pad(6.0)
                                .rounded(5.0)
                                .bg(pal.line)
                                .flex_row()
                                .items_center()
                                .whitespace_nowrap()
                                .child(
                                    kui_ui::text_el(ui, kui::tr(ui, "Draft", "草稿"))
                                        .text_size(11.0)
                                        .font_medium()
                                        .text_color(pal.muted)
                                        .whitespace_nowrap()
                                )
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .max_w(420.0)
                        .min_h(52.0)
                        .px_pad(14.0)
                        .py_pad(10.0)
                        .rounded_tl(4.0)
                        .rounded_tr(12.0)
                        .rounded_br(12.0)
                        .rounded_bl(12.0)
                        .bg(pal.side)
                        .border_1()
                        .border_color(pal.line)
                        .flex_col()
                        .justify_center()
                        .gap(8.0)
                        .child(greeting_inner)
                )
                .child(aka_row);
        },
        Chat => {
            let alias_ref: const u8[:] = if aliases.len > 0 { aliases[0] } else { brand_display };
            let q_el = if is_zh {
                kui_ui::text_el(ui, str(alias_ref, " 包含团队单点登录 SSO 吗？"))
                    .text_size(12.5)
                    .text_color(mono_fg)
            } else {
                kui_ui::text_el(ui, str("Does ", alias_ref, " include team SSO?"))
                    .text_size(12.5)
                    .text_color(mono_fg)
            };
            let a_el = if is_zh {
                kui_ui::text_el(ui, str(brand_display, " 商业版默认内置 SAML SSO 与 SCIM 目录同步。"))
                    .text_size(12.5)
                    .line_height(18.0)
                    .text_color(pal.ink)
            } else {
                kui_ui::text_el(ui, str("Yes — ", brand_display, " Business includes SAML SSO and SCIM out of the box."))
                    .text_size(12.5)
                    .line_height(18.0)
                    .text_color(pal.ink)
            };
            specimen_card = specimen_card
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .justify_end()
                        .child(
                            kui_ui::div(ui)
                                .max_w(300.0)
                                .px_pad(12.0)
                                .py_pad(8.0)
                                .rounded_tl(12.0)
                                .rounded_tr(4.0)
                                .rounded_bl(12.0)
                                .rounded_br(12.0)
                                .bg(mono_bg)
                                .child(q_el)
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(10.0)
                        .child(kui_ui::div(ui).mt(4.0).child(obw_agent_mark(ui, agent_seed, mark_color)))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .max_w(360.0)
                                .px_pad(13.0)
                                .py_pad(9.0)
                                .rounded_tl(4.0)
                                .rounded_tr(12.0)
                                .rounded_br(12.0)
                                .rounded_bl(12.0)
                                .bg(pal.side)
                                .border_1()
                                .border_color(pal.line)
                                .child(a_el)
                        )
                )
                .child(aka_row);
        },
        Email => {
            let init_ch = initial_char_buf(brand_display);
            let body_el = if is_zh {
                kui_ui::text_el(ui, str("以下是来自 ", brand_display, " 助手的会话摘要，并附带 ", s.domain, " 参考链接。"))
                    .text_size(12.5)
                    .line_height(18.0)
                    .text_color(pal.ink)
            } else {
                kui_ui::text_el(ui, str("Here is a summary from the ", brand_display, " assistant, plus links from ", s.domain, "."))
                    .text_size(12.5)
                    .line_height(18.0)
                    .text_color(pal.ink)
            };
            specimen_card = specimen_card
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .pb(10.0)
                        .border_b_1()
                        .border_color(pal.line)
                        .flex_row()
                        .items_center()
                        .gap(9.0)
                        .child(
                            kui_ui::div(ui)
                                .size(22.0)
                                .flex_none()
                                .rounded(6.0)
                                .bg(mono_bg)
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(
                                    kui_ui::text_el(ui, init_ch)
                                        .text_size(11.0)
                                        .font_semibold()
                                        .text_color(mono_fg)
                                )
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_col()
                                .child(
                                    kui_ui::text_el(ui, str(brand_display, " Support"))
                                        .text_size(12.5)
                                        .font_medium()
                                        .text_color(pal.ink)
                                        .truncate()
                                        .whitespace_nowrap()
                                )
                                .child(
                                    kui_ui::text_el(ui, str("support@", s.domain))
                                        .text_size(11.0)
                                        .text_color(pal.faint)
                                        .truncate()
                                        .whitespace_nowrap()
                                )
                        )
                )
                .child(body_el)
                .child(aka_row);
        },
    }

    let specimen_tx = kui::pro_view_transition(
        ui,
        kui_ui::eid_child(base, "brand-specimen-tx"),
        spec_key_h as i64,
        specimen_card,
    );

    let chart_card = render_conversations_chart(ui, bar_fill, pal);
    let domain_init = initial_char_buf(fallback_brand);
    let knowledge_card = render_knowledge_table(ui, s.domain, domain_init, mono_bg, mono_fg, pal);

    // Interactive preview tabs strip with pro_pill_indicator + 4th skeleton tab
    let pv_surface = kui_ui::eid_child(base, "preview-specimen-pill");
    let active_mode_idx = specimen_mode_index(s.specimen_mode);
    let pv_pill_ready = ui.bounds_of(pv_surface).size.width >= 1.0 && ui.bounds_of(pv_tab_eid(base, active_mode_idx)).size.height >= 1.0;

    var pv_tabs = kui_ui::div(ui)
        .id_u64(pv_surface)
        .relative()
        .w_full()
        .px_pad(16.0)
        .py_pad(10.0)
        .border_b_1()
        .border_color(pal.line)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui::pro_pill_indicator(
            ui,
            pv_surface,
            pv_tab_eid(base, active_mode_idx),
            7.0,
            pal.side,
            pal.line_firm,
            false,
        ));
    for mi in 0..3 {
        pv_tabs = pv_tabs.child(render_preview_tab(ui, base, mi, active_mode_idx, pv_pill_ready, mono_bg, pal));
    }
    pv_tabs = pv_tabs.child(
        kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "pv-tab-skel"))
            .h(28.0)
            .pl(10.0)
            .pr(12.0)
            .rounded(7.0)
            .border_1()
            .border_color(pal.line)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(sk_sq(ui, 10.0, 3.0, pal.sk))
            .child(sk_bar(ui, 84.0, 8.0, pal.sk))
    );

    let content = kui_ui::div(ui)
        .w_full()
        .pt(20.0)
        .pb(40.0)
        .px_pad(16.0)
        .flex_col()
        .gap(28.0)
        .child(render_skeleton_kpis(ui, pal))
        .child(render_section(ui, kui::tr(ui, "Your assistant", "你的助手"), specimen_tx, pal))
        .child(render_section(ui, kui::tr(ui, "Conversations", "对话量"), chart_card, pal))
        .child(render_section(ui, kui::tr(ui, "Knowledge", "知识库"), knowledge_card, pal));

    var body = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .child(render_body_top_bar(ui, pal))
        .child(pv_tabs)
        .child(content);
    if !is_flat {
        body = body
            .mt(8.0)
            .mb(8.0)
            .rounded_tl(10.0)
            .rounded_bl(10.0)
            .bg(pal.card)
            .border_t_1()
            .border_l_1()
            .border_b_1()
            .border_color(pal.line);
    }

    let win = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "pv-win"))
        .w_full()
        .min_h(1193.0)
        .rounded_tl(12.0)
        .bg(if is_flat { pal.card } else { pal.page })
        .border_t_1()
        .border_l_1()
        .border_color(pal.line)
        .overflow_hidden()
        .flex_row()
        .child(side)
        .child(body);

    kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "pv-pane"))
        .absolute()
        .top(56.0)
        .bottom(0.0)
        .left(preview_w)
        .right(0.0)
        .pl(8.0)
        .overflow_hidden()
        .flex_col()
        .child(kui_ui::div(ui).w_full().flex_col().mt(24.0 + offset_y).child(win))
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .right(0.0)
                .h(22.0)
                .bg_gradient(pal.bg, pal.bg.opacity(0.0), 1.5707963)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .bottom(0.0)
                .left(0.0)
                .right(0.0)
                .h(190.0)
                .bg_gradient(pal.bg.opacity(0.0), pal.bg, 1.5707963)
        )
}

// --- Left Step Form Body (Loading / Empty / Interactive Form) ---

fn render_step_body(
    s: const OnboardingBrandScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    pal: ObwTokens,
    rm: bool,
) -> kui_ui::El {
    if s.loading {
        let phase: f32 = if rm { 0.0 } else { ((kui_ui::now_secs() * 0.7) % 1.0) as f32 };
        if !rm { ui.request_animation_frame(); }
        return kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "loading-skeleton"))
            .w_full()
            .max_w(440.0)
            .flex_col()
            .items_center()
            .gap(14.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 4.0, 2.0, phase + 0.1))
            .child(kui::pro_skeleton_bar_shimmer(ui, 260.0, 26.0, 6.0, phase + 0.2))
            .child(kui::pro_skeleton_bar_shimmer(ui, 310.0, 14.0, 4.0, phase + 0.3))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(14.0)
                    .flex_row()
                    .justify_center()
                    .child(kui::pro_skeleton_bar_shimmer(ui, min(440.0, max(220.0, ui.viewport_w - 48.0)), 44.0, 12.0, phase + 0.4))
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .gap(8.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, 86.0, 26.0, 7.0, phase + 0.5))
                    .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 26.0, 7.0, phase + 0.6))
            );
    }

    if s.empty {
        let reset_id = kui_ui::eid_child(base, "empty-reset");
        let reset_hov = ui.is_hovered(reset_id);
        let cta_lbl = kui::tr(ui, "Use domain suggestion", "使用域名推荐名称");
        let cta = kui_ui::div(ui)
            .id_u64(reset_id)
            .role(kgpui::Role.Button)
            .aria_label(cta_lbl)
            .tab_index(0)
            .mt(4.0)
            .h(30.0)
            .px_pad(12.0)
            .rounded(7.0)
            .bg(pal.dark_fill)
            .opacity(if reset_hov { 0.88 } else { 1.0 })
            .cursor_pointer()
            .focus_ring(pal.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, cta_lbl)
                    .text_size(12.5)
                    .font_medium()
                    .text_color(pal.on_dark)
                    .whitespace_nowrap()
            );
        return kui_ui::div(ui)
            .id_u64(kui_ui::eid_child(base, "empty-wrap"))
            .w_full()
            .max_w(440.0)
            .child(
                kui::pro_empty_state(
                    ui,
                    kui::ProIcon.Building,
                    kui::tr(ui, "No company name set", "尚未设置公司名称"),
                    kui::tr(
                        ui,
                        "Add the primary name and short forms customers use when referring to your workspace.",
                        "添加客户常用来称呼你工作区的主名称与简称。",
                    ),
                )
                .child(cta)
            );
    }

    let trimmed_input = trim_ws_buf80(s.name_editor.value);
    let ed_focused = ui.is_focused(s.name_editor.id);
    let add_disabled = trimmed_input.len == 0;
    let go_disabled = s.names.len == 0 && add_disabled;

    let focus_t = kui_ui::clamp01(kui::pro_spring_f32(
        ui,
        kui_ui::eid_child(base, "name-focus-sp"),
        if ed_focused { 1.0 } else { 0.0 },
        0.18,
    ));
    let add_alpha = max(0.45, min(1.0, kui::pro_spring_f32(
        ui,
        kui_ui::eid_child(base, "brand-add-sp"),
        if add_disabled { 0.45 } else { 1.0 },
        0.18,
    )));
    let go_alpha = max(0.45, min(1.0, kui::pro_spring_f32(
        ui,
        kui_ui::eid_child(base, "brand-go-sp"),
        if go_disabled { 0.45 } else { 1.0 },
        0.18,
    )));

    // Progress dashes (.ui-obw-steps)
    var steps_bar = kui_ui::div(ui).mb(20.0).flex_row().items_center().gap(4.0);
    for idx in 1..(s.steps + 1) {
        steps_bar = steps_bar.child(
            kui_ui::div(ui)
                .w(16.0)
                .h(3.0)
                .rounded(2.0)
                .bg(if idx <= s.step { pal.dark_fill } else { pal.line })
        );
    }

    // Responsive 4-ring concentric gradient aura behind input pill (exact Rust geometry)
    let glow_alpha: f32 = (if pal.dark { 0.032 } else { 0.044 }) * (1.0 + 0.32 * focus_t);
    var glow_wrap = kui_ui::div(ui).relative().w_full();
    for ri in 0..4 {
        let iy = AURA_INSET_Y[ri];
        let ix = AURA_INSET_X[ri];
        let rad = AURA_RADIUS[ri];
        glow_wrap = glow_wrap
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .top(iy)
                    .bottom(iy)
                    .left(ix)
                    .right(ix * 0.2)
                    .rounded(rad)
                    .bg_gradient(
                        pal.blue.opacity(glow_alpha),
                        pal.purple.opacity(glow_alpha * 0.85),
                        0.0872665,
                    )
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .top(iy)
                    .bottom(iy)
                    .left(ix * 0.2)
                    .right(ix)
                    .rounded(rad)
                    .bg_gradient(
                        pal.purple.opacity(glow_alpha * 0.75),
                        pal.pink.opacity(glow_alpha),
                        0.0872665,
                    )
            );
    }

    // Add (+) button — NO cursor_pointer() when disabled!
    let add_id = kui_ui::eid_child(base, "add-name");
    let add_hov = ui.is_hovered(add_id);
    var add_btn = kui_ui::div(ui)
        .id_u64(add_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Add name", "添加名称"))
        .tab_index(if add_disabled { -1 } else { 0 })
        .disabled(add_disabled)
        .size(28.0)
        .flex_none()
        .rounded(8.0)
        .bg(pal.card)
        .border_1()
        .border_color(if !add_disabled && add_hov { pal.line_firm } else { pal.line })
        .opacity(add_alpha)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, pal.ink));
    if !add_disabled {
        add_btn = add_btn.cursor_pointer().focus_ring(pal.focus);
    }

    // Continue (->) button — NO cursor_pointer() when disabled!
    let go_id = kui_ui::eid_child(base, "continue");
    let go_hov = ui.is_hovered(go_id);
    let go_fill = if s.has_brand_color { s.brand_color } else { pal.dark_fill };
    let go_fg = if s.has_brand_color { kui_ui::rgb(0xffffff) } else { pal.on_dark };
    var go_btn = kui_ui::div(ui)
        .id_u64(go_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Continue", "继续"))
        .tab_index(if go_disabled { -1 } else { 0 })
        .disabled(go_disabled)
        .size(28.0)
        .flex_none()
        .rounded(8.0)
        .bg(go_fill)
        .opacity(if !go_disabled && go_hov { go_alpha * 0.88 } else { go_alpha })
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 14.0, go_fg));
    if !go_disabled {
        go_btn = go_btn.cursor_pointer().focus_ring(pal.focus);
    }

    let is_name_err = s.error_kind == BrandErrorKind.AlreadyAdded || s.error_kind == BrandErrorKind.EmptyContinue;
    let box_border = if is_name_err {
        pal.red.opacity(0.55)
    } else {
        kui::pro_mix_color(pal.line, pal.line_firm, focus_t)
    };

    let ph_buf = placeholder_text(s, ui);
    let input_box = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "box"))
        .relative()
        .w_full()
        .h(44.0)
        .pl(14.0)
        .pr(8.0)
        .rounded(12.0)
        .bg(pal.card)
        .border_1()
        .border_color(box_border)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .h(22.0)
                .flex_row()
                .items_center()
                .child(kui::input_line(ui, s.name_editor, ph_buf, 13.0, 22.0, pal.ink, pal.faint, pal.blue.opacity(0.22)))
        )
        .child(add_btn)
        .child(go_btn);

    glow_wrap = glow_wrap.child(input_box);

    // Company name chips row (NO invented suggestion chips!)
    var chips_row = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "chips"))
        .mt(10.0)
        .min_h(26.0)
        .w_full()
        .flex_row()
        .flex_wrap()
        .justify_center()
        .items_center()
        .gap(6.0);
    for ci in 0..s.names.len {
        chips_row = chips_row.child(render_brand_chip(ui, base, ci, s.names[ci], pal));
    }

    // Mode segmented pill strip (`Card | Chat | Email`) + Brand accent disclosure (`● Accent v`)
    let mode_surface = kui_ui::eid_child(base, "brand-mode-pill");
    let active_mode_idx = specimen_mode_index(s.specimen_mode);
    let mode_pill_ready = ui.bounds_of(mode_surface).size.width >= 1.0
        && ui.bounds_of(mode_tab_eid(base, active_mode_idx)).size.height >= 1.0;

    var mode_strip = kui_ui::div(ui)
        .id_u64(mode_surface)
        .relative()
        .p(2.0)
        .rounded(8.0)
        .bg(pal.line)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(kui::pro_pill_indicator(
            ui,
            mode_surface,
            mode_tab_eid(base, active_mode_idx),
            6.0,
            pal.card,
            pal.line,
            !pal.dark,
        ));
    for mi in 0..3 {
        mode_strip = mode_strip.child(render_mode_tab(ui, base, mi, active_mode_idx, mode_pill_ready, pal));
    }

    let swatches_open = s.palette_open || s.show_color_swatches;
    let kit_id = kui_ui::eid_child(base, "brand-kit-toggle");
    let kit_hov = ui.is_hovered(kit_id);
    let accent_lbl = kui::tr(ui, "Accent", "品牌色");
    let kit_toggle = kui_ui::div(ui)
        .id_u64(kit_id)
        .role(kgpui::Role.Button)
        .aria_label(accent_lbl)
        .expanded(swatches_open)
        .tab_index(0)
        .h(28.0)
        .px_pad(9.0)
        .rounded(8.0)
        .bg(pal.card)
        .border_1()
        .border_color(if swatches_open || kit_hov { pal.line_firm } else { pal.line })
        .cursor_pointer()
        .focus_ring(pal.focus)
        .flex_row()
        .items_center()
        .gap(6.0)
        .whitespace_nowrap()
        .child(kui_ui::div(ui).size(10.0).rounded_full().bg(go_fill))
        .child(
            kui_ui::text_el(ui, accent_lbl)
                .text_size(12.0)
                .font_medium()
                .text_color(pal.ink)
                .whitespace_nowrap()
        )
        .child(kui::pro_icon(
            ui,
            if swatches_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
            11.0,
            pal.faint,
        ));

    let kit_bar = kui_ui::div(ui)
        .mt(12.0)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(8.0)
        .child(mode_strip)
        .child(kit_toggle);

    // Expandable swatches & custom hex panel driven by pro_phase + pro_fold
    let sw_amt = kui::pro_phase(ui, kui_ui::eid_child(base, "swatches-phase"), swatches_open, 0.22, 0.18);
    let hex_open = swatches_open && s.custom_hex_open;
    let hex_amt = kui::pro_phase(ui, kui_ui::eid_child(base, "custom-hex-phase"), hex_open, 0.20, 0.16);

    var form_col = kui_ui::div(ui)
        .w_full()
        .mt(28.0)
        .flex_col()
        .items_center()
        .child(glow_wrap)
        .child(chips_row)
        .child(kit_bar);

    if swatches_open || sw_amt > 0.002 {
        let default_active = !s.has_swatch_hex;
        let def_id = kui_ui::eid_child(base, "swatch-default");
        var swatch_row = kui_ui::div(ui)
            .mt(10.0)
            .flex_row()
            .items_center()
            .justify_center()
            .gap(6.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(def_id)
                    .role(kgpui::Role.RadioButton)
                    .aria_label(kui::tr(ui, "Monochrome brand accent", "黑白默认品牌色"))
                    .checked(default_active)
                    .tab_index(0)
                    .size(18.0)
                    .rounded_full()
                    .bg(pal.dark_fill)
                    .border_2()
                    .border_color(if default_active { pal.focus } else { kgpui::transparent_black() })
                    .cursor_pointer()
                    .focus_ring(pal.focus)
            );
        for si in 0..6 {
            swatch_row = swatch_row.child(render_swatch_dot(ui, base, si, s.has_swatch_hex, s.brand_swatch_hex, pal));
        }
        let hex_btn_id = kui_ui::eid_child(base, "swatch-hex-btn");
        let hex_hov = ui.is_hovered(hex_btn_id);
        swatch_row = swatch_row.child(
            kui_ui::div(ui)
                .id_u64(hex_btn_id)
                .role(kgpui::Role.Button)
                .aria_label("#Hex")
                .expanded(s.custom_hex_open)
                .tab_index(0)
                .ml(2.0)
                .h(20.0)
                .px_pad(6.0)
                .rounded(5.0)
                .bg(if s.custom_hex_open { pal.line } else { pal.card })
                .border_1()
                .border_color(if hex_hov { pal.line_firm } else { pal.line })
                .cursor_pointer()
                .focus_ring(pal.focus)
                .flex_row()
                .items_center()
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, "#Hex").text_size(11.0).font_medium().text_color(pal.muted).whitespace_nowrap())
        );

        var swatches_wrap = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .items_center()
            .child(swatch_row);

        if hex_open || hex_amt > 0.002 {
            let active_hex_buf = if s.has_swatch_hex { format_hex_upper(s.brand_swatch_hex) } else { buf16("") };
            let active_hex_str: const u8[:] = if s.has_swatch_hex { active_hex_buf } else { "#171717 · Monochrome" };
            let active_hex_key: i64 = if s.has_swatch_hex { s.brand_swatch_hex } else { -1 };

            let token_badge = kui_ui::div(ui)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .px_pad(6.0)
                        .py_pad(1.0)
                        .rounded(4.0)
                        .bg(pal.line)
                        .child(
                            kui_ui::text_el(ui, active_hex_str)
                                .text_size(11.5)
                                .font_mono()
                                .text_color(pal.ink)
                                .whitespace_nowrap()
                        )
                );

            var presets_row = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0);
            for pi in 0..2 {
                presets_row = presets_row.child(render_preset_hex_btn(ui, base, pi, s.has_swatch_hex, s.brand_swatch_hex, pal));
            }

            let hex_focused = ui.is_focused(s.hex_editor.id);
            let hex_focus_t = kui_ui::clamp01(kui::pro_spring_f32(
                ui,
                kui_ui::eid_child(base, "hex-focus-sp"),
                if hex_focused { 1.0 } else { 0.0 },
                0.18,
            ));
            let hex_bdr = if s.error_kind == BrandErrorKind.InvalidHex {
                pal.red.opacity(0.55)
            } else {
                kui::pro_mix_color(pal.line, pal.line_firm, hex_focus_t)
            };
            let hex_apply_id = kui_ui::eid_child(base, "hex-apply");
            let hex_apply_hov = ui.is_hovered(hex_apply_id);
            let apply_lbl = kui::tr(ui, "Apply", "应用");

            let hex_panel = kui_ui::div(ui)
                .w_full()
                .mt(8.0)
                .px_pad(10.0)
                .py_pad(7.0)
                .rounded(8.0)
                .bg(pal.card)
                .border_1()
                .border_color(pal.line)
                .flex_col()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(
                                    kui_ui::text_el(ui, kui::tr(ui, "Token", "色值"))
                                        .flex_none()
                                        .text_size(11.5)
                                        .text_color(pal.muted)
                                        .whitespace_nowrap()
                                )
                                .child(
                                    kui_ui::div(ui)
                                        .flex_1()
                                        .min_w_0()
                                        .flex_row()
                                        .items_center()
                                        .child(kui::pro_view_transition(
                                            ui,
                                            kui_ui::eid_child(base, "active-hex-tx"),
                                            active_hex_key,
                                            token_badge,
                                        ))
                                )
                        )
                        .child(presets_row)
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .h(24.0)
                                .px_pad(7.0)
                                .rounded(5.0)
                                .bg(pal.side)
                                .border_1()
                                .border_color(hex_bdr)
                                .flex_row()
                                .items_center()
                                .child(kui::input_line(ui, s.hex_editor, "#RRGGBB", 11.5, 20.0, pal.ink, pal.faint, pal.blue.opacity(0.22)))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(hex_apply_id)
                                .role(kgpui::Role.Button)
                                .aria_label(apply_lbl)
                                .tab_index(0)
                                .h(24.0)
                                .px_pad(8.0)
                                .rounded(5.0)
                                .bg(if hex_apply_hov { pal.line_firm } else { pal.line })
                                .cursor_pointer()
                                .focus_ring(pal.focus)
                                .flex_row()
                                .items_center()
                                .whitespace_nowrap()
                                .child(
                                    kui_ui::text_el(ui, apply_lbl)
                                        .text_size(11.0)
                                        .font_medium()
                                        .text_color(pal.ink)
                                        .whitespace_nowrap()
                                )
                        )
                );

            swatches_wrap = swatches_wrap.child(kui::pro_fold(
                ui,
                kui_ui::eid_child(base, "custom-hex-fold"),
                hex_amt,
                68.0,
                hex_panel,
            ));
        }

        form_col = form_col.child(kui::pro_fold(
            ui,
            kui_ui::eid_child(base, "swatches-fold"),
            sw_amt,
            40.0,
            swatches_wrap,
        ));
    }

    // Reserved min_h(16) live status / error hint slot with pro_phase presence animation
    let has_hint = s.error_kind != BrandErrorKind.None || s.names.len >= 2;
    let hint_amt = kui::pro_phase(ui, kui_ui::eid_child(base, "brand-hint-pres"), has_hint, 0.18, 0.14);
    var hint_slot = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "hint-slot"))
        .w_full()
        .mt(12.0)
        .min_h(16.0)
        .flex_row()
        .items_center()
        .justify_center();

    if has_hint || hint_amt > 0.002 {
        let effective_err = if s.error_kind != BrandErrorKind.None { s.error_kind } else if s.names.len < 2 { s.last_error_kind } else { BrandErrorKind.None };
        let is_err = effective_err != BrandErrorKind.None;
        let hint_col = if is_err { pal.red } else { pal.faint };
        let hint_buf: u8[..128] = match effective_err {
            AlreadyAdded => buf128(kui::tr(ui, "Already added", "已添加该名称")),
            EmptyContinue => buf128(kui::tr(ui, "Enter your company name to continue.", "请输入公司名称以继续。")),
            InvalidHex => buf128(kui::tr(ui, "Enter a 6-digit hex color like #2563EB.", "请输入 6 位十六进制色值，如 #2563EB。")),
            None => if s.names.len >= 2 {
                buf128(str(s.names.len, " ", kui::tr(ui, "names", "个名称"), " · ", s.names[0]))
            } else {
                buf128("")
            },
        };
        if hint_buf.len > 0 {
            hint_slot = hint_slot.child(
                kui_ui::div(ui)
                    .relative()
                    .top(3.0 * (1.0 - hint_amt))
                    .opacity(hint_amt)
                    .child(
                        kui_ui::text_el(ui, hint_buf)
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(hint_col)
                            .text_center()
                    )
            );
        }
    }
    form_col = form_col.child(hint_slot);

    kui_ui::div(ui)
        .w_full()
        .max_w(440.0)
        .flex_col()
        .items_center()
        .child(steps_bar)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "What's your company called?", "你的公司叫什么名字？"))
                .w_full()
                .text_size(24.0)
                .line_height(32.0)
                .font_medium()
                .text_color(pal.ink)
                .text_center()
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(6.0)
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Your assistant introduces itself with it. Add short forms, too.",
                            "助手会用这个名字展示名称，也可以添加常用简称。",
                        ),
                    )
                    .w_full()
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(pal.muted)
                    .text_center()
                )
        )
        .child(form_col)
}

// --- Input & Event Processing (executed BEFORE building UI to prevent 1-frame staleness) ---

fn has_key_down(ui: const kui_ui::Ui&, key_a: const u8[:], key_b: const u8[:] = "", block_mods: bool = false) -> bool {
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            if block_mods && (ev.meta || ev.ctrl) { continue; }
            let k = ui.event_key_name(ev);
            if k == key_a || (key_b.len > 0 && k == key_b) { return true; }
        }
    }
    false
}

fn process_interactions(s: OnboardingBrandScreen&, ui: kui_ui::Ui&, base: u64, rm: bool) {
    // Lazily ensure persistent Editor IDs if caller constructed struct without `new()`
    if s.name_editor.id == 0 {
        s.name_editor = kui::editor_new(str(s.id_str, "-name-ed"), kui::InputMode.InlineSingle, "Add a short form");
    }
    if s.hex_editor.id == 0 {
        s.hex_editor = kui::editor_new(str(s.id_str, "-hex-ed"), kui::InputMode.InlineSingle, "#RRGGBB");
    }

    // Track open timestamp & demo auto-type
    let now_s = kui_ui::now_secs();
    if s.opened_at < 0.0 { s.opened_at = now_s; }
    let elapsed_ms = ((now_s - s.opened_at) * 1000.0) as f32;

    if s.auto_focus && !s.did_auto_focus && !s.loading && !s.empty {
        s.did_auto_focus = true;
        ui.set_focus(s.name_editor.id, false);
    }

    if s.auto_type.len > 0 && !s.auto_type_halted && !s.loading && !s.empty {
        let total_chars = kui::utf8_char_count(s.auto_type);
        if rm {
            s.auto_type_halted = true;
            s.auto_type_index = total_chars;
            s.name_editor.set_text(s.auto_type);
        } else {
            let desired = min(total_chars, floor(elapsed_ms / 65.0) as i64);
            if desired > s.auto_type_index {
                s.auto_type_index = desired;
                s.name_editor.set_text(utf8_prefix_chars(s.auto_type, desired));
            }
            if desired < total_chars {
                ui.request_animation_frame();
            } else {
                s.auto_type_halted = true;
            }
        }
    }

    // Top bar & footer clicks
    let back_id = kui_ui::eid_child(base, "back");
    let logout_id = kui_ui::eid_child(base, "logout");
    let terms_id = kui_ui::eid_child(base, "terms");
    let privacy_id = kui_ui::eid_child(base, "privacy");

    if s.show_back && ui.was_clicked(back_id) {
        s.emit_event(OnboardingBrandEvent.Back);
        s.show_toast(kui::tr(ui, "Returned to website step", "已返回网站设置步骤"));
    }
    if ui.was_clicked(logout_id) {
        s.emit_event(OnboardingBrandEvent.Logout);
        s.show_toast(str(kui::tr(ui, "Signed out of ", "已退出 "), s.email));
    }
    if ui.was_clicked(terms_id) {
        s.emit_event(OnboardingBrandEvent.OpenLegal { target: buf16("terms") });
        s.show_toast(str(s.product, " ", kui::tr(ui, "Terms of Service", "服务条款")));
    }
    if ui.was_clicked(privacy_id) {
        s.emit_event(OnboardingBrandEvent.OpenLegal { target: buf16("privacy") });
        s.show_toast(str(s.product, " ", kui::tr(ui, "Privacy Policy", "隐私政策")));
    }

    // Empty state reset CTA
    if s.empty && !s.loading {
        if ui.was_clicked(kui_ui::eid_child(base, "empty-reset")) {
            s.empty = false;
            if s.names.len == 0 {
                s.names.push(extract_brand_name(s.domain));
            }
        }
        return;
    }

    if s.loading { return; }

    // Escape closes swatch picker & custom hex fold
    if has_key_down(ui, "Escape", "escape") {
        if s.palette_open || s.show_color_swatches || s.custom_hex_open {
            s.palette_open = false;
            s.show_color_swatches = false;
            s.custom_hex_open = false;
        } else if s.error_kind != BrandErrorKind.None {
            s.error_kind = BrandErrorKind.None;
        }
    }

    // Backspace on empty name input pops last brand chip (matching Rust capture_key_down)
    if ui.is_focused(s.name_editor.id) && s.name_editor.value.len == 0 && s.names.len > 0 {
        if has_key_down(ui, "Backspace", "backspace", true) {
            s.auto_type_halted = true;
            let _ = s.remove_name(s.names.len - 1);
        }
    }

    // Persistent Name Editor input handling
    var name_ev = kui::edit_input(s.name_editor, ui);
    if name_ev == kui::EditEvent.None && ui.is_focused(s.name_editor.id) && has_key_down(ui, "Enter") {
        name_ev = kui::EditEvent.Submitted;
    }
    if name_ev == kui::EditEvent.Changed {
        if s.auto_type.len > 0 && !s.auto_type_halted && !starts_with_bytes(s.auto_type, s.name_editor.value) {
            s.auto_type_halted = true;
        }
        let last_pos, last_len = find_last_comma_delim(s.name_editor.value);
        if last_pos >= 0 {
            var complete_buf: u8[..256] = [];
            complete_buf.append(s.name_editor.value[0..last_pos]);
            var tail_start = last_pos + last_len;
            while tail_start < s.name_editor.value.len && is_ascii_ws(s.name_editor.value[tail_start]) {
                tail_start += 1;
            }
            var tail_buf: u8[..256] = [];
            if tail_start < s.name_editor.value.len {
                tail_buf.append(s.name_editor.value[tail_start..s.name_editor.value.len]);
            }
            let _ = s.add_name(complete_buf);
            s.name_editor.set_text(tail_buf);
        } else if s.error_kind != BrandErrorKind.None {
            s.error_kind = BrandErrorKind.None;
        }
    } else if name_ev == kui::EditEvent.Submitted {
        s.auto_type_halted = true;
        let lo, hi = trim_ws_bounds(s.name_editor.value);
        if hi > lo {
            let _ = s.commit_editor();
        } else {
            let ok = s.submit();
            if ok {
                s.show_toast(kui::tr(ui, "Brand identity saved — continuing to tone setup", "品牌信息已保存，正在进入语气设置"));
            }
        }
    }

    // Persistent Custom Hex Editor input handling
    let swatches_open_pre = s.palette_open || s.show_color_swatches;
    if swatches_open_pre && s.custom_hex_open {
        var hex_ev = kui::edit_input(s.hex_editor, ui);
        if hex_ev == kui::EditEvent.None && ui.is_focused(s.hex_editor.id) && has_key_down(ui, "Enter") {
            hex_ev = kui::EditEvent.Submitted;
        }
        if hex_ev == kui::EditEvent.Changed && s.error_kind == BrandErrorKind.InvalidHex {
            s.error_kind = BrandErrorKind.None;
        } else if hex_ev == kui::EditEvent.Submitted {
            let _ = s.apply_custom_hex();
        }
    }

    // Add (+) & Continue (->) button clicks
    let pre_trimmed = trim_ws_buf80(s.name_editor.value);
    let add_disabled_pre = pre_trimmed.len == 0;
    let go_disabled_pre = s.names.len == 0 && add_disabled_pre;

    if !add_disabled_pre && ui.was_clicked(kui_ui::eid_child(base, "add-name")) {
        s.auto_type_halted = true;
        let _ = s.commit_editor();
    }
    if !go_disabled_pre && ui.was_clicked(kui_ui::eid_child(base, "continue")) {
        s.auto_type_halted = true;
        let _ = s.continue_from_ui(ui);
    }

    // Brand chip remove button clicks
    var rm_idx: i64 = -1;
    for ci in 0..s.names.len {
        if ui.was_clicked(rm_chip_eid(base, ci)) { rm_idx = ci; break; }
    }
    if rm_idx >= 0 {
        let _ = s.remove_name(rm_idx);
    }

    // Specimen mode tabs (both left toolbar strip and right preview strip)
    for mi in 0..3 {
        if ui.was_clicked(mode_tab_eid(base, mi)) || ui.was_clicked(pv_tab_eid(base, mi)) {
            s.specimen_mode = specimen_mode_from_index(mi);
        }
    }

    // Accent palette disclosure & swatch/preset/apply clicks
    if ui.was_clicked(kui_ui::eid_child(base, "brand-kit-toggle")) {
        let next = !(s.palette_open || s.show_color_swatches);
        s.palette_open = next;
        s.show_color_swatches = next;
        if !next { s.custom_hex_open = false; }
    }

    if s.palette_open || s.show_color_swatches {
        if ui.was_clicked(kui_ui::eid_child(base, "swatch-default")) {
            s.set_brand_swatch(false, 0);
        }
        for si in 0..6 {
            if ui.was_clicked(swatch_eid(base, si)) {
                s.set_brand_swatch(true, BRAND_SWATCH_HEXES[si]);
            }
        }
        if ui.was_clicked(kui_ui::eid_child(base, "swatch-hex-btn")) {
            s.custom_hex_open = !s.custom_hex_open;
        }
        if s.custom_hex_open {
            for pi in 0..2 {
                if ui.was_clicked(preset_hex_eid(base, pi)) {
                    s.set_brand_swatch(true, HEX_PRESETS[pi]);
                }
            }
            if ui.was_clicked(kui_ui::eid_child(base, "hex-apply")) {
                let _ = s.apply_custom_hex();
            }
        }
    }
}

// --- Main Render Entrypoint ---

fn render(s: OnboardingBrandScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let pal = resolve_tokens(ui.dark_mode);
    let rm = kui::disabled_motion() || ui.reduced_motion;

    // Process ALL state mutations before constructing elements (zero 1-frame stale lag)
    s.process_interactions(ui, base, rm);

    // Smooth vertical intro glide (-92px -> -128px over 420ms, exact Rust formula)
    let now_s = kui_ui::now_secs();
    let elapsed_ms = ((now_s - s.opened_at) * 1000.0) as f32;
    let target_offset_y: f32 = -128.0;
    let offset_y: f32 = if rm || elapsed_ms >= 420.0 {
        target_offset_y
    } else {
        ui.request_animation_frame();
        let glide_t = kui::pro_ease(elapsed_ms / 420.0);
        -92.0 + (target_offset_y - -92.0) * glide_t
    };

    // Responsive layout metrics (exact Rust breakpoints)
    let container_w = ui.viewport_w;
    let narrow = container_w < 740.0;
    let compact_side = container_w <= 1120.0;
    let split_ratio: f32 = if container_w < 1040.0 { 0.48 } else { 0.50 };
    let left_pad: f32 = if narrow { 20.0 } else if container_w < 980.0 { 24.0 } else { 40.0 };
    let preview_w = round(container_w * split_ratio);

    let top_bar = render_top_bar(s, ui, base, narrow, pal);
    let step_body = render_step_body(s, ui, base, pal, rm);
    let footer = render_footer(s, ui, base, narrow, pal);

    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size_full()
        .min_h(560.0)
        .bg(pal.bg)
        .text_color(pal.ink)
        .text_size(13.0)
        .overflow_hidden()
        .flex_col();

    if !narrow {
        root = root.child(render_dashboard_preview(s, ui, base, preview_w, compact_side, offset_y, pal));
    }

    root = root
        .child(top_bar)
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "left-col"))
                .flex_1()
                .min_h_0()
                .w_pct(if narrow { 1.0 } else { split_ratio })
                .px_pad(left_pad)
                .py_pad(24.0)
                .flex_col()
                .items_center()
                .justify_center()
                .child(step_body)
        )
        .child(footer);

    if s.toast_message.len > 0 {
        root = root.child(kui::pro_timed_toast(
            ui,
            kui_ui::eid_child(base, "toast"),
            s.toast_timer,
            s.toast_message,
        ));
    }

    root
}

// --- Session-Isolated Demo Entrypoint (previews[16] + begin_demo) ---

var previews: OnboardingBrandScreen[16] = [OnboardingBrandScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("onboarding-brand:preview") {
        s = new("onboarding-brand");
    }
    s.render(ui)
}
