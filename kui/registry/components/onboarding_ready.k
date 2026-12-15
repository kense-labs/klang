// OnboardingReadyScreen — Step 4 of 4 in the AI assistant onboarding wizard:
// summarizes configured domains, assistant identity, voice style, and handover target
// with verifiable launch checklist, expandable rows, starter prompt switcher, clipboard
// actions, and a fully populated live dashboard preview.
// 1:1 source-accurate pure-K port of KUI registry/src/components/onboarding_ready.rs.

namespace kui_onboarding_ready;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.clipboard;
import components.pro_chrome;
import components.app_shell;

const LUMEN_MARK_SVG: const u8[:] = "<rect x=\"3\" y=\"3\" width=\"11\" height=\"11\" rx=\"2.6\" fill=\"currentColor\"></rect><path d=\"M16.5 9H18.4C19.8359 9 21 10.1641 21 11.6V18.4C21 19.8359 19.8359 21 18.4 21H11.6C10.1641 21 9 19.8359 9 18.4V16.5H14C15.3807 16.5 16.5 15.3807 16.5 14V9Z\" fill=\"currentColor\"></path>";

const LOGOUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

const HELP_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></circle><path d=\"M9.5 9.5C9.5 8.11929 10.6193 7 12 7C13.3807 7 14.5 8.11929 14.5 9.5C14.5 10.3569 14.0689 11.1131 13.4117 11.5636C12.7283 12.0319 12 12.6716 12 13.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M12.125 16.75H12M12.25 16.75C12.25 16.8881 12.1381 17 12 17C11.8619 17 11.75 16.8881 11.75 16.75C11.75 16.6119 11.8619 16.5 12 16.5C12.1381 16.5 12.25 16.6119 12.25 16.75Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

const CHART_BAR_PCTS: f32[28] = [
    0.36, 0.45, 0.40, 0.54, 0.49, 0.63, 0.56, 0.47, 0.67, 0.74, 0.65, 0.78, 0.72, 0.58,
    0.67, 0.80, 0.87, 0.78, 0.69, 0.83, 0.92, 0.85, 0.76, 0.89, 0.96, 0.87, 1.00, 0.94,
];

// 7 sidebar skeleton navigation groups matching `SIDE_NAV_GROUPS` in onboarding_ready.rs.
const SIDE_NAV_WIDTHS: f32[16] = [
    75.0, 67.0,
    59.0, 75.0,
    80.0, 72.0,
    56.0, 64.0,
    83.0, 69.0, 59.0,
    72.0, 64.0,
    80.0, 56.0, 67.0,
];
const SIDE_NAV_STARTS: i64[7] = [0, 2, 4, 6, 8, 11, 13];
const SIDE_NAV_COUNTS: i64[7] = [2, 2, 2, 2, 3, 2, 3];

// --- Public Domain Types & Helpers (1:1 parity with onboarding_ready.rs) ---

enum OnboardingReadyTone {
    Friendly,
    Neutral,
    Formal,
}

fn capitalized_en(tone: OnboardingReadyTone) -> const u8[:] {
    match tone {
        Friendly => "Friendly",
        Neutral => "Neutral",
        Formal => "Formal",
    }
}

fn label_zh(tone: OnboardingReadyTone) -> const u8[:] {
    match tone {
        Friendly => "友好",
        Neutral => "中性",
        Formal => "正式",
    }
}

enum OnboardingReadyLength {
    Short,
    Balanced,
    Detailed,
}

fn lower_en(length: OnboardingReadyLength) -> const u8[:] {
    match length {
        Short => "short",
        Balanced => "balanced",
        Detailed => "detailed",
    }
}

fn label_zh(length: OnboardingReadyLength) -> const u8[:] {
    match length {
        Short => "简短",
        Balanced => "适中",
        Detailed => "详尽",
    }
}

enum OnboardingEditStep {
    Website,
    Brand,
    Tone,
}

fn step_number(step: OnboardingEditStep) -> u8 {
    match step {
        Website => 1,
        Brand => 2,
        Tone => 3,
    }
}

enum StarterPromptKind {
    Support,
    Pricing,
    Docs,
}

fn as_str(kind: StarterPromptKind) -> const u8[:] {
    match kind {
        Support => "support",
        Pricing => "pricing",
        Docs => "docs",
    }
}

fn starter_index(kind: StarterPromptKind) -> i64 {
    match kind {
        Support => 0,
        Pricing => 1,
        Docs => 2,
    }
}

fn starter_from_index(idx: i64) -> StarterPromptKind {
    if idx == 1 { return StarterPromptKind.Pricing; }
    if idx == 2 { return StarterPromptKind.Docs; }
    StarterPromptKind.Support
}

fn starter_label(kind: StarterPromptKind, ui: const kui_ui::Ui&) -> const u8[:] {
    match kind {
        Support => kui::tr(ui, "Support", "客服"),
        Pricing => kui::tr(ui, "Pricing", "定价"),
        Docs => kui::tr(ui, "Docs", "文档"),
    }
}

fn starter_description(kind: StarterPromptKind, ui: const kui_ui::Ui&) -> const u8[:] {
    match kind {
        Support => kui::tr(
            ui,
            "Greets visitors and resolves account & billing questions.",
            "主动问候访客并解答账户与账单咨询。",
        ),
        Pricing => kui::tr(
            ui,
            "Compares subscription tiers, seat bands, and proration.",
            "对比订阅套餐、席位档位及按比例计费规则。",
        ),
        Docs => kui::tr(
            ui,
            "Guides builders to quickstarts, SDKs, and API references.",
            "引导开发者快速定位入门指南、SDK 与 API 文档。",
        ),
    }
}

fn starter_greeting(kind: StarterPromptKind, assistant_name: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    match kind {
        Support => {
            push_capped256(out, "Hi, I'm ");
            push_capped256(out, assistant_name);
            push_capped256(out, " – ask me anything about our products, plans or your account.");
        },
        Pricing => {
            push_capped256(out, "Welcome! I'm ");
            push_capped256(out, assistant_name);
            push_capped256(out, " – compare plans, seats, or ask for an enterprise quote.");
        },
        Docs => {
            push_capped256(out, "Hey! I'm ");
            push_capped256(out, assistant_name);
            push_capped256(out, " – tell me what you're building and I'll link the exact docs.");
        },
    }
    out
}

enum OnboardingReadyEvent {
    Finish,
    Edit { step: OnboardingEditStep },
    Back,
    Logout,
    OpenLegal { target: u8[..32] },
}

// --- Bounded Buffer & String Formatting Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn buf32(src: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    let n = min(src.len, 32);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = min(src.len, 64);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = min(src.len, 96);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = min(src.len, 128);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn push_capped64(dst: u8[..64]&, chunk: const u8[:]) {
    let rem = max(0, 64 - dst.len);
    let n = min(chunk.len, rem);
    if n > 0 { dst.append(chunk[0..n]); }
}

fn push_capped96(dst: u8[..96]&, chunk: const u8[:]) {
    let rem = max(0, 96 - dst.len);
    let n = min(chunk.len, rem);
    if n > 0 { dst.append(chunk[0..n]); }
}

fn push_capped256(dst: u8[..256]&, chunk: const u8[:]) {
    let rem = max(0, 256 - dst.len);
    let n = min(chunk.len, rem);
    if n > 0 { dst.append(chunk[0..n]); }
}

fn is_ascii_ws(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\r' || b == '\n'
}

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = src.len;
    while lo < hi && is_ascii_ws(src[lo]) { lo += 1; }
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn starts_with(src: const u8[:], prefix: const u8[:]) -> bool {
    if src.len < prefix.len { return false; }
    for i in 0..prefix.len {
        if src[i] != prefix[i] { return false; }
    }
    true
}

fn eq_ascii_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
    }
    true
}

fn is_alnum_byte(b: u8) -> bool {
    (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b >= 128
}

fn is_common_subdomain(label: const u8[:]) -> bool {
    eq_ascii_ci(label, "www")
        || eq_ascii_ci(label, "docs")
        || eq_ascii_ci(label, "help")
        || eq_ascii_ci(label, "support")
        || eq_ascii_ci(label, "app")
        || eq_ascii_ci(label, "api")
        || eq_ascii_ci(label, "blog")
}

// Format the English voice summary phrase ("Neutral, balanced replies").
fn format_voice_summary(tone: OnboardingReadyTone, length: OnboardingReadyLength) -> u8[..64] {
    var out: u8[..64] = [];
    push_capped64(out, capitalized_en(tone));
    push_capped64(out, ", ");
    push_capped64(out, lower_en(length));
    push_capped64(out, " replies");
    out
}

// Format the handover summary value, falling back to "Nobody – it answers itself" when unset/blank.
fn format_handover_summary(handover_to: const u8[:]) -> u8[..128] {
    let trimmed = trim_ws(handover_to);
    if trimmed.len > 0 {
        return buf128(trimmed);
    }
    buf128("Nobody – it answers itself")
}

// Exact port of `brand_from_domain` from onboarding_ready.rs:148-198.
fn brand_from_domain(domain: const u8[:]) -> u8[..64] {
    let trimmed = trim_ws(domain);
    let without_scheme = if starts_with(trimmed, "https://") {
        trimmed[8..trimmed.len]
    } else if starts_with(trimmed, "http://") {
        trimmed[7..trimmed.len]
    } else {
        trimmed
    };

    var host_end: i64 = without_scheme.len;
    for i in 0..without_scheme.len {
        let ch = without_scheme[i];
        if ch == '/' || ch == '?' || ch == '#' || ch == ':' {
            host_end = i;
            break;
        }
    }
    var h_lo: i64 = 0;
    var h_hi: i64 = host_end;
    while h_lo < h_hi && without_scheme[h_lo] == '.' { h_lo += 1; }
    while h_hi > h_lo && without_scheme[h_hi - 1] == '.' { h_hi -= 1; }
    let host = without_scheme[h_lo..h_hi];

    var lbl_starts: i64[..16] = [];
    var lbl_ends: i64[..16] = [];
    var pos: i64 = 0;
    while pos < host.len {
        while pos < host.len && host[pos] == '.' { pos += 1; }
        let st = pos;
        while pos < host.len && host[pos] != '.' { pos += 1; }
        if pos > st && lbl_starts.len < 16 {
            lbl_starts.push(st);
            lbl_ends.push(pos);
        }
    }

    var chosen_lo: i64 = 0;
    var chosen_hi: i64 = 0;
    if lbl_starts.len == 1 {
        chosen_lo = lbl_starts[0];
        chosen_hi = lbl_ends[0];
    } else if lbl_starts.len >= 2 {
        let first_lbl = host[lbl_starts[0]..lbl_ends[0]];
        if lbl_starts.len >= 3 && is_common_subdomain(first_lbl) {
            chosen_lo = lbl_starts[1];
            chosen_hi = lbl_ends[1];
        } else {
            chosen_lo = lbl_starts[0];
            chosen_hi = lbl_ends[0];
        }
    }

    let chosen = host[chosen_lo..chosen_hi];
    var out: u8[..64] = [];
    var wpos: i64 = 0;
    while wpos < chosen.len {
        while wpos < chosen.len && (chosen[wpos] == '-' || chosen[wpos] == '_') { wpos += 1; }
        let wst = wpos;
        while wpos < chosen.len && chosen[wpos] != '-' && chosen[wpos] != '_' { wpos += 1; }
        if wpos > wst {
            var has_alnum = false;
            for ci in wst..wpos {
                if is_alnum_byte(chosen[ci]) { has_alnum = true; break; }
            }
            if has_alnum {
                if out.len > 0 && out.len < 64 { out.push(' '); }
                for ci in wst..wpos {
                    if out.len >= 64 { break; }
                    var ch = chosen[ci];
                    if ci == wst {
                        if ch >= 'a' && ch <= 'z' { ch -= 32; }
                    } else {
                        if ch >= 'A' && ch <= 'Z' { ch += 32; }
                    }
                    out.push(ch);
                }
            }
        }
    }

    if out.len == 0 {
        return buf64("Northwind");
    }
    out
}

fn first_alnum_upper(src: const u8[:]) -> u8[..4] {
    var out: u8[..4] = [];
    for i in 0..src.len {
        let ch = src[i];
        if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') {
            var up = ch;
            if up >= 'a' && up <= 'z' { up -= 32; }
            out.push(up);
            return out;
        }
    }
    out.push('N');
    out
}

// --- Visual Tokens (exact 1:1 match with ObwTokens in onboarding_ready.rs) ---

struct ObwTokens {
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
    green_dot: kgpui::Hsla,
    green_soft: kgpui::Hsla,
    green_ink: kgpui::Hsla,
    mark: kgpui::Hsla,
    focus: kgpui::Hsla,
}

fn resolve_tokens(dark: bool) -> ObwTokens {
    let pro = kui::pro_palette();
    let blue_c = if pro.dark == dark {
        pro.blue
    } else if dark {
        kui_ui::rgb(0x4fb0fe)
    } else {
        kui_ui::rgb(0x0190fe)
    };
    if dark {
        return ObwTokens {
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
            blue: blue_c,
            green_dot: kui_ui::rgb(0x5fc88a),
            green_soft: kgpui::hsla(145.0 / 360.0, 0.48, 0.58, 0.14),
            green_ink: kui_ui::rgb(0x7dcf9f),
            mark: kui_ui::rgba(0x4d8dffda),
            focus: pro.focus,
        };
    }
    ObwTokens {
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
        blue: blue_c,
        green_dot: kui_ui::rgb(0x5fc88a),
        green_soft: kgpui::hsla(145.0 / 360.0, 0.48, 0.58, 0.14),
        green_ink: kui_ui::rgb(0x1e8a4f),
        mark: kui_ui::rgba(0x0060e2c7),
        focus: pro.focus,
    }
}

// --- OnboardingReadyScreen State, Builders, Accessors & Mutators ---

struct OnboardingReadyScreen {
    id_str: const u8[:] = "onboarding-ready",
    domains: u8[..96][..16] = [],
    has_brand: bool = false,
    brand: u8[..64] = [],
    aliases: u8[..64][..8] = [],
    has_name: bool = false,
    name: u8[..96] = [],
    tone: OnboardingReadyTone = OnboardingReadyTone.Neutral,
    length: OnboardingReadyLength = OnboardingReadyLength.Balanced,
    has_handover: bool = true,
    handover_to: u8[..96] = [],
    show_edit: bool = true,
    show_back: bool = true,
    email: u8[..96] = [],
    product: u8[..64] = [],
    layout: kui::AppShellLayout = kui::AppShellLayout.Inset,
    step: i64 = 4,
    steps: i64 = 4,
    auto_focus: bool = false,
    did_auto_focus: bool = false,
    loading: bool = false,
    empty: bool = false,
    expanded_row: i64 = -1,
    verified_checks: bool[4] = [true, true, true, true],
    starter_prompt: StarterPromptKind = StarterPromptKind.Support,
    preview_tab: i64 = 0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer { started: -100.0 },
    toast_msg: u8[..96] = [],
    opened_at: f64 = -1.0,
    events: OnboardingReadyEvent[..16] = [],
}

fn new(id_name: const u8[:] = "onboarding-ready") -> OnboardingReadyScreen {
    var screen = OnboardingReadyScreen {
        id_str: id_name,
        has_brand: false,
        has_name: false,
        tone: OnboardingReadyTone.Neutral,
        length: OnboardingReadyLength.Balanced,
        has_handover: true,
        handover_to: buf96("support@northwind.com"),
        show_edit: true,
        show_back: true,
        email: buf96("alex@northwind.com"),
        product: buf64("Lumen"),
        layout: kui::AppShellLayout.Inset,
        step: 4,
        steps: 4,
        auto_focus: false,
        did_auto_focus: false,
        loading: false,
        empty: false,
        expanded_row: -1,
        verified_checks: [true, true, true, true],
        starter_prompt: StarterPromptKind.Support,
        preview_tab: 0,
        toast_timer: kui::ProToastTimer { started: -100.0 },
        opened_at: -1.0,
        ..
    };
    screen.domains.push(buf96("northwind.com"));
    screen.aliases.push(buf64("Northwind Co."));
    screen
}

// 16 Builders (exact 1:1 parity with onboarding_ready.rs:423-536)

fn with_domains(s: OnboardingReadyScreen, items: const u8[:][:]) -> OnboardingReadyScreen {
    var out = s;
    out.domains.resize(0);
    for item in items {
        if trim_ws(item).len > 0 && out.domains.len < 16 {
            out.domains.push(buf96(item));
        }
    }
    out
}

fn with_brand(s: OnboardingReadyScreen, brand_in: const u8[:]) -> OnboardingReadyScreen {
    var out = s;
    if trim_ws(brand_in).len > 0 {
        out.has_brand = true;
        out.brand = buf64(brand_in);
    } else {
        out.has_brand = false;
        out.brand.resize(0);
    }
    out
}

fn with_aliases(s: OnboardingReadyScreen, items: const u8[:][:]) -> OnboardingReadyScreen {
    var out = s;
    out.aliases.resize(0);
    for item in items {
        if trim_ws(item).len > 0 && out.aliases.len < 8 {
            out.aliases.push(buf64(item));
        }
    }
    out
}

fn with_name(s: OnboardingReadyScreen, name_in: const u8[:]) -> OnboardingReadyScreen {
    var out = s;
    if trim_ws(name_in).len > 0 {
        out.has_name = true;
        out.name = buf96(name_in);
    } else {
        out.has_name = false;
        out.name.resize(0);
    }
    out
}

fn with_tone(s: OnboardingReadyScreen, tone_in: OnboardingReadyTone) -> OnboardingReadyScreen {
    OnboardingReadyScreen { tone: tone_in, ..s }
}

fn with_length(s: OnboardingReadyScreen, length_in: OnboardingReadyLength) -> OnboardingReadyScreen {
    OnboardingReadyScreen { length: length_in, ..s }
}

fn with_handover_to(s: OnboardingReadyScreen, addr: const u8[:]) -> OnboardingReadyScreen {
    var out = s;
    if trim_ws(addr).len > 0 {
        out.has_handover = true;
        out.handover_to = buf96(addr);
    } else {
        out.has_handover = false;
        out.handover_to.resize(0);
    }
    out
}

fn with_show_edit(s: OnboardingReadyScreen, show: bool) -> OnboardingReadyScreen {
    OnboardingReadyScreen { show_edit: show, ..s }
}

fn with_show_back(s: OnboardingReadyScreen, show: bool) -> OnboardingReadyScreen {
    OnboardingReadyScreen { show_back: show, ..s }
}

fn with_email(s: OnboardingReadyScreen, email_in: const u8[:]) -> OnboardingReadyScreen {
    var out = s;
    out.email = buf96(email_in);
    out
}

fn with_product(s: OnboardingReadyScreen, product_in: const u8[:]) -> OnboardingReadyScreen {
    var out = s;
    out.product = buf64(product_in);
    out
}

fn with_layout(s: OnboardingReadyScreen, layout_in: kui::AppShellLayout) -> OnboardingReadyScreen {
    OnboardingReadyScreen { layout: layout_in, ..s }
}

fn with_step(s: OnboardingReadyScreen, step_in: i64, steps_in: i64) -> OnboardingReadyScreen {
    let clamped_step = max(1, step_in);
    let clamped_steps = max(clamped_step, steps_in);
    OnboardingReadyScreen { step: clamped_step, steps: clamped_steps, ..s }
}

fn with_auto_focus(s: OnboardingReadyScreen, enabled: bool) -> OnboardingReadyScreen {
    OnboardingReadyScreen { auto_focus: enabled, ..s }
}

fn with_loading(s: OnboardingReadyScreen, loading_in: bool) -> OnboardingReadyScreen {
    OnboardingReadyScreen { loading: loading_in, ..s }
}

fn with_empty(s: OnboardingReadyScreen, empty_in: bool) -> OnboardingReadyScreen {
    OnboardingReadyScreen { empty: empty_in, ..s }
}

// Accessors & Mutators (exact 1:1 parity with onboarding_ready.rs:539-624)

fn domains(s: const OnboardingReadyScreen&) -> const u8[..96][:] {
    s.domains[..]
}

fn resolved_brand(s: const OnboardingReadyScreen&) -> u8[..64] {
    if s.has_brand {
        let trimmed = trim_ws(s.brand);
        if trimmed.len > 0 {
            return buf64(trimmed);
        }
    }
    if s.domains.len > 0 {
        return brand_from_domain(s.domains[0]);
    }
    brand_from_domain("northwind.com")
}

fn assistant_name(s: const OnboardingReadyScreen&) -> u8[..96] {
    if s.has_name {
        let trimmed = trim_ws(s.name);
        if trimmed.len > 0 {
            return buf96(trimmed);
        }
    }
    let b = s.resolved_brand();
    var out: u8[..96] = [];
    push_capped96(out, b);
    push_capped96(out, " Assistant");
    out
}

fn voice_summary(s: const OnboardingReadyScreen&, ui: const kui_ui::Ui&) -> u8[..64] {
    if kui::tr(ui, "en", "zh") == "zh" {
        var out: u8[..64] = [];
        push_capped64(out, label_zh(s.tone));
        push_capped64(out, "，");
        push_capped64(out, label_zh(s.length));
        push_capped64(out, "回复");
        return out;
    }
    format_voice_summary(s.tone, s.length)
}

fn handover_summary(s: const OnboardingReadyScreen&, ui: const kui_ui::Ui&) -> u8[..128] {
    if s.has_handover {
        let trimmed = trim_ws(s.handover_to);
        if trimmed.len > 0 {
            return buf128(trimmed);
        }
    }
    buf128(kui::tr(ui, "Nobody – it answers itself", "无——由助手独立回答"))
}

fn emit_event(s: OnboardingReadyScreen&, ev: OnboardingReadyEvent) {
    if s.events.len >= 16 {
        for i in 0..15 {
            s.events[i] = s.events[i + 1];
        }
        s.events[15] = ev;
    } else {
        s.events.push(ev);
    }
}

fn clear_events(s: OnboardingReadyScreen&) {
    s.events.resize(0);
}

fn finish(s: OnboardingReadyScreen&) {
    s.emit_event(OnboardingReadyEvent.Finish);
}

fn edit_step(s: OnboardingReadyScreen&, step_in: OnboardingEditStep) {
    s.emit_event(OnboardingReadyEvent.Edit { step: step_in });
}

fn is_loading(s: const OnboardingReadyScreen&) -> bool {
    s.loading
}

fn set_loading(s: OnboardingReadyScreen&, loading_in: bool) {
    s.loading = loading_in;
}

fn is_empty(s: const OnboardingReadyScreen&) -> bool {
    s.empty
}

fn set_empty(s: OnboardingReadyScreen&, empty_in: bool) {
    s.empty = empty_in;
}

fn show_toast(s: OnboardingReadyScreen&, msg: const u8[:]) {
    s.toast_msg = buf96(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn verified_count(s: const OnboardingReadyScreen&) -> i64 {
    var cnt: i64 = 0;
    for i in 0..4 {
        if s.verified_checks[i] { cnt += 1; }
    }
    cnt
}

fn primary_domain_of(s: const OnboardingReadyScreen&) -> u8[..96] {
    if s.domains.len > 0 {
        return s.domains[0];
    }
    buf96("northwind.com")
}

// --- Pure Visual Helper Builders (Extracted out of loops for compiler safety) ---

fn sk_bar(ui: kui_ui::Ui&, w_px: f32, h_px: f32, bg_c: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(4.0).bg(bg_c)
}

fn sk_sq(ui: kui_ui::Ui&, side: f32, rad: f32, bg_c: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).size(side).flex_none().rounded(rad).bg(bg_c)
}

fn sk_sq_rect(ui: kui_ui::Ui&, w_px: f32, h_px: f32, rad: f32, bg_c: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(rad).bg(bg_c)
}

fn obw_agent_mark_cell(ui: kui_ui::Ui&, on: bool, color: kgpui::Hsla) -> kui_ui::El {
    kui_ui::div(ui)
        .size(3.0)
        .rounded(0.75)
        .bg(if on { color } else { kgpui::transparent_black() })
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
            row_el = row_el.child(obw_agent_mark_cell(ui, cells[r * 3 + c], color));
        }
        grid = grid.child(row_el);
    }
    grid
}

fn render_step_dash(ui: kui_ui::Ui&, lit: bool, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .w(16.0)
        .h(3.0)
        .rounded(2.0)
        .bg(if lit { pal.dark_fill } else { pal.line })
}

fn render_domain_detail_chip(ui: kui_ui::Ui&, dom: const u8[:], pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .h(20.0)
        .px_pad(7.0)
        .rounded(5.0)
        .bg(pal.card)
        .border_1()
        .border_color(pal.line)
        .flex_row()
        .items_center()
        .gap(5.0)
        .whitespace_nowrap()
        .child(kui_ui::div(ui).size(5.0).flex_none().rounded_full().bg(pal.green_dot))
        .child(kui_ui::text_el(ui, dom).text_size(11.5).text_color(pal.ink))
}

fn render_alias_detail_chip(ui: kui_ui::Ui&, al: const u8[:], pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .px_pad(6.0)
        .py_pad(1.0)
        .rounded(4.0)
        .bg(pal.blue.opacity(0.10))
        .whitespace_nowrap()
        .child(kui_ui::text_el(ui, al).text_size(11.0).font_medium().text_color(pal.blue))
}

fn render_aka_alias_chip(ui: kui_ui::Ui&, al: const u8[:], pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .max_w(140.0)
        .h(18.0)
        .px_pad(6.0)
        .rounded(5.0)
        .bg(pal.blue.opacity(0.10))
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, al)
                .text_size(11.0)
                .font_medium()
                .text_color(pal.blue)
                .truncate()
        )
}

fn starter_tab_id(base: u64, kind: StarterPromptKind) -> u64 {
    match kind {
        Support => key(base, "starter-wf-support"),
        Pricing => key(base, "starter-wf-pricing"),
        Docs => key(base, "starter-wf-docs"),
    }
}

fn render_starter_tab(
    ui: kui_ui::Ui&,
    tid: u64,
    lbl: const u8[:],
    active: bool,
    hov: bool,
    pal: ObwTokens,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(tid)
        .role(kgpui::Role.Tab)
        .aria_label(lbl)
        .selected(active)
        .tab_index(0)
        .relative()
        .h(22.0)
        .px_pad(8.0)
        .rounded(5.0)
        .cursor_pointer()
        .focus_ring(pal.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .whitespace_nowrap()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(11.5)
                .font_medium()
                .text_color(if active || hov { pal.ink } else { pal.muted })
        )
}

fn render_side_nav_item(ui: kui_ui::Ui&, compact_side: bool, bar_w: f32, pal: ObwTokens) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(sk_sq(ui, 10.0, 3.0, pal.sk));
    if !compact_side {
        row = row.child(sk_bar(ui, bar_w, 8.0, pal.sk));
    }
    row
}

fn render_side_nav_group(
    ui: kui_ui::Ui&,
    compact_side: bool,
    start_i: i64,
    cnt: i64,
    pal: ObwTokens,
) -> kui_ui::El {
    var nav = kui_ui::div(ui).flex_col().gap(12.0);
    if compact_side {
        nav = nav.items_center();
    } else {
        nav = nav.px_pad(4.0).child(sk_bar(ui, 30.0, 6.0, pal.sk));
    }
    for k in 0..cnt {
        nav = nav.child(render_side_nav_item(ui, compact_side, SIDE_NAV_WIDTHS[start_i + k], pal));
    }
    nav
}

fn preview_tab_label(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Overview", "概览"); }
    if idx == 1 { return kui::tr(ui, "Conversations", "对话"); }
    if idx == 2 { return kui::tr(ui, "Knowledge", "知识库"); }
    kui::tr(ui, "Settings", "设置")
}

fn render_preview_tab(
    ui: kui_ui::Ui&,
    tid: u64,
    lbl: const u8[:],
    active: bool,
    hov: bool,
    pal: ObwTokens,
) -> kui_ui::El {
    var tab = kui_ui::div(ui)
        .id_u64(tid)
        .role(kgpui::Role.Tab)
        .aria_label(lbl)
        .selected(active)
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
        .gap(8.0)
        .whitespace_nowrap()
        .child(sk_sq(ui, 10.0, 3.0, pal.sk))
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(12.0)
                .font_medium()
                .text_color(if active { pal.ink } else { pal.muted })
        );
    if !active {
        tab = tab.border_1().border_color(if hov { pal.line_firm } else { pal.line });
    }
    tab
}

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
        .gap(12.0)
        .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 14.0, pal.faint))
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Overview", "概览"))
                .text_size(13.0)
                .font_medium()
                .text_color(pal.muted)
                .whitespace_nowrap()
        )
        .child(kui_ui::div(ui).flex_1())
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

fn render_section(ui: kui_ui::Ui&, title: const u8[:], card: kui_ui::El, pal: ObwTokens) -> kui_ui::El {
    let head = kui_ui::div(ui)
        .min_h(28.0)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, title)
                .text_size(14.0)
                .line_height(14.0)
                .font_medium()
                .text_color(pal.ink)
                .whitespace_nowrap()
        )
        .child(sk_bar(ui, 246.0, 8.0, pal.sk));
    kui_ui::div(ui).w_full().flex_col().gap(14.0).child(head).child(card)
}

fn render_chart_hairline(ui: kui_ui::Ui&, frac: f32, max_bar_h: f32, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .absolute()
        .left(0.0)
        .right(0.0)
        .top(frac * max_bar_h)
        .h(1.0)
        .bg(pal.line)
}

fn render_chart_bar(ui: kui_ui::Ui&, pct: f32, max_bar_h: f32, pal: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(round(pct * max_bar_h))
        .rounded_tl(3.0)
        .rounded_tr(3.0)
        .bg(pal.sk)
}

fn render_y_tick(ui: kui_ui::Ui&, pal: ObwTokens) -> kui_ui::El {
    sk_bar(ui, 26.0, 8.0, pal.sk)
}

fn render_conversations_chart(ui: kui_ui::Ui&, base: u64, pal: ObwTokens) -> kui_ui::El {
    let max_bar_h: f32 = 176.0;
    let fracs: f32[4] = [0.0, 0.25, 0.50, 0.75];

    var plot_bars = kui_ui::div(ui)
        .relative()
        .flex_1()
        .min_w_0()
        .h_full()
        .pb(4.0)
        .flex_row()
        .items_end()
        .gap(6.0);
    for fi in 0..4 {
        plot_bars = plot_bars.child(render_chart_hairline(ui, fracs[fi], max_bar_h, pal));
    }
    for bi in 0..28 {
        plot_bars = plot_bars.child(render_chart_bar(ui, CHART_BAR_PCTS[bi], max_bar_h, pal));
    }

    var y_ticks = kui_ui::div(ui).h_full().pb(4.0).flex_col().justify_between();
    for _ in 0..5 {
        y_ticks = y_ticks.child(render_y_tick(ui, pal));
    }

    kui_ui::div(ui)
        .id_u64(key(base, "preview-conv-chart"))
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

fn table_cell(
    ui: kui_ui::Ui&,
    width_px: f32,
    centered: bool,
    pal: ObwTokens,
    inner: kui_ui::El,
) -> kui_ui::El {
    var cell = kui_ui::div(ui).h_full().flex_row().items_center().child(inner);
    if width_px > 0.0 {
        cell = cell.w(width_px).flex_none().border_r_1().border_color(pal.line);
    } else {
        cell = cell.flex_1().min_w_0();
    }
    if centered {
        cell = cell.justify_center();
    } else {
        cell = cell.px_pad(12.0);
    }
    cell
}

fn render_knowledge_row(
    ui: kui_ui::Ui&,
    idx: i64,
    total_rows: i64,
    has_dom: bool,
    dom: const u8[:],
    pal: ObwTokens,
) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().h(34.0).flex_row();
    if idx + 1 < total_rows {
        row = row.border_b_1().border_color(pal.line);
    }
    if has_dom {
        let init = first_alnum_upper(brand_from_domain(dom));
        return row
            .child(table_cell(ui, 44.0, true, pal, sk_bar(ui, 10.0, 8.0, pal.sk)))
            .child(table_cell(
                ui,
                200.0,
                false,
                pal,
                kui_ui::div(ui)
                    .min_w_0()
                    .flex_1()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .size(15.0)
                            .flex_none()
                            .rounded(4.0)
                            .bg(pal.dark_fill)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .child(kui_ui::text_el(ui, init).text_size(9.0).font_medium().text_color(pal.on_dark))
                    )
                    .child(
                        kui_ui::text_el(ui, dom)
                            .min_w_0()
                            .flex_1()
                            .truncate()
                            .text_size(13.0)
                            .font_medium()
                            .text_color(pal.ink)
                    ),
            ))
            .child(table_cell(
                ui,
                120.0,
                false,
                pal,
                kui_ui::div(ui)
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
                    ),
            ))
            .child(table_cell(
                ui,
                0.0,
                false,
                pal,
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                    .child(sk_bar(ui, 104.0, 8.0, pal.sk)),
            ));
    }

    row
        .child(table_cell(ui, 44.0, true, pal, sk_bar(ui, 10.0, 8.0, pal.sk)))
        .child(table_cell(
            ui,
            200.0,
            false,
            pal,
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                .child(sk_bar(ui, 104.0, 8.0, pal.sk)),
        ))
        .child(table_cell(
            ui,
            120.0,
            false,
            pal,
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                .child(sk_bar(ui, 52.0, 8.0, pal.sk)),
        ))
        .child(table_cell(
            ui,
            0.0,
            false,
            pal,
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(sk_sq(ui, 10.0, 3.0, pal.sk))
                .child(sk_bar(ui, 104.0, 8.0, pal.sk)),
        ))
}

fn render_knowledge_table(
    ui: kui_ui::Ui&,
    base: u64,
    s: const OnboardingReadyScreen&,
    pal: ObwTokens,
) -> kui_ui::El {
    let header = kui_ui::div(ui)
        .w_full()
        .h(36.0)
        .bg(pal.side)
        .border_b_1()
        .border_color(pal.line)
        .flex_row()
        .child(table_cell(ui, 44.0, true, pal, sk_bar(ui, 10.0, 8.0, pal.sk)))
        .child(table_cell(ui, 200.0, false, pal, sk_bar(ui, 56.0, 8.0, pal.sk)))
        .child(table_cell(ui, 120.0, false, pal, sk_bar(ui, 40.0, 8.0, pal.sk)))
        .child(table_cell(ui, 0.0, false, pal, sk_bar(ui, 72.0, 8.0, pal.sk)));

    var tbl = kui_ui::div(ui)
        .id_u64(key(base, "preview-know-table"))
        .w_full()
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .overflow_hidden()
        .flex_col()
        .child(header);

    let total_rows: i64 = 6;
    for idx in 0..total_rows {
        let has_dom = idx < s.domains.len;
        let dom_slice: const u8[:] = if has_dom { s.domains[idx] } else { "" };
        tbl = tbl.child(render_knowledge_row(ui, idx, total_rows, has_dom, dom_slice, pal));
    }
    tbl
}

// --- Section Renderers ---

fn render_top_bar(
    s: const OnboardingReadyScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    pal: ObwTokens,
) -> kui_ui::El {
    var bar = kui_ui::div(ui)
        .w_full()
        .h(56.0)
        .flex_none()
        .pl(if narrow { 16.0 } else { 24.0 })
        .pr(if narrow { 16.0 } else { 20.0 })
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
        let back_id = key(base, "back");
        let back_hov = ui.is_hovered(back_id);
        let back_lbl = kui::tr(ui, "Back", "返回");
        bar = bar.child(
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
                .focus_ring(pal.focus)
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .whitespace_nowrap()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowLeft, 14.0, pal.faint))
                .child(kui_ui::text_el(ui, back_lbl).text_size(13.0).font_medium().text_color(pal.ink))
        );
    }

    bar = bar.child(kui_ui::div(ui).flex_1());

    if !narrow {
        bar = bar.child(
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
                )
                .child(
                    kui_ui::text_el(ui, s.email)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(pal.muted)
                )
        );
    }

    let logout_id = key(base, "logout");
    let logout_hov = ui.is_hovered(logout_id);
    let logout_lbl = kui::tr(ui, "Log out", "退出登录");
    bar.child(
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
            .focus_ring(pal.focus)
            .flex_row()
            .items_center()
            .gap(6.0)
            .cursor_pointer()
            .whitespace_nowrap()
            .child(kui::pro_svg(ui, LOGOUT_SVG, 14.0, 24.0, pal.faint))
            .child(kui_ui::text_el(ui, logout_lbl).text_size(13.0).font_medium().text_color(pal.ink))
    )
}

fn render_footer(
    s: const OnboardingReadyScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    pal: ObwTokens,
) -> kui_ui::El {
    let terms_id = key(base, "terms");
    let priv_id = key(base, "privacy");
    let terms_hov = ui.is_hovered(terms_id);
    let priv_hov = ui.is_hovered(priv_id);
    let terms_lbl = kui::tr(ui, "Terms", "条款");
    let priv_lbl = kui::tr(ui, "Privacy", "隐私");

    var copy_buf: u8[..96] = [];
    push_capped96(copy_buf, "© 2026 ");
    push_capped96(copy_buf, s.product);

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
            kui_ui::text_el(ui, copy_buf)
                .text_size(12.0)
                .line_height(16.0)
                .text_color(pal.faint)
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
                        .text_color(if terms_hov { pal.muted } else { pal.faint })
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(priv_id)
                .role(kgpui::Role.Button)
                .aria_label(priv_lbl)
                .tab_index(0)
                .cursor_pointer()
                .focus_ring(pal.focus)
                .child(
                    kui_ui::text_el(ui, priv_lbl)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(if priv_hov { pal.muted } else { pal.faint })
                )
        )
}

fn render_summary_row(
    s: const OnboardingReadyScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    row_idx: i64,
    edit_suffix: const u8[:],
    dt_label: const u8[:],
    dd_content: kui_ui::El,
    detail_content: kui_ui::El,
    edit_aria: const u8[:],
    pal: ObwTokens,
) -> kui_ui::El {
    let checked = s.verified_checks[row_idx];
    let is_open = s.expanded_row == row_idx;

    let chk_id = kui_ui::eid_index(key(base, "ready-chk"), row_idx);
    let exp_id = kui_ui::eid_index(key(base, "ready-exp"), row_idx);
    let exp_hov = ui.is_hovered(exp_id);
    let edit_id = key(base, edit_suffix);
    let edit_hov = ui.is_hovered(edit_id);

    var chk_box = kui_ui::div(ui)
        .id_u64(chk_id)
        .role(kgpui::Role.CheckBox)
        .aria_label(dt_label)
        .checked(checked)
        .tab_index(0)
        .size(15.0)
        .flex_none()
        .rounded(4.0)
        .border_1()
        .border_color(if checked { pal.green_dot } else { pal.line_firm })
        .bg(if checked { pal.green_dot } else { kgpui::transparent_black() })
        .cursor_pointer()
        .focus_ring(pal.focus)
        .flex_row()
        .items_center()
        .justify_center();
    if checked {
        chk_box = chk_box.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.0, kui_ui::rgb(0xffffff)));
    }

    var head_row = kui_ui::div(ui)
        .w_full()
        .min_h(36.0)
        .px_pad(4.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(chk_box)
        .child(
            kui_ui::div(ui)
                .id_u64(exp_id)
                .role(kgpui::Role.Button)
                .aria_label(dt_label)
                .expanded(is_open)
                .tab_index(0)
                .flex_1()
                .min_w_0()
                .py_pad(4.0)
                .rounded(6.0)
                .bg(if exp_hov { pal.side } else { kgpui::transparent_black() })
                .cursor_pointer()
                .focus_ring(pal.focus)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .w(96.0)
                        .flex_none()
                        .child(
                            kui_ui::text_el(ui, dt_label)
                                .text_size(13.0)
                                .text_color(pal.faint)
                                .whitespace_nowrap()
                        )
                )
                .child(kui_ui::div(ui).flex_1().min_w_0().child(dd_content))
                .child(kui::pro_icon(
                    ui,
                    if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                    12.0,
                    pal.faint,
                ))
        );

    if s.show_edit {
        let edit_lbl = kui::tr(ui, "Edit", "编辑");
        head_row = head_row.child(
            kui_ui::div(ui)
                .id_u64(edit_id)
                .role(kgpui::Role.Button)
                .aria_label(edit_aria)
                .tab_index(0)
                .h(26.0)
                .px_pad(8.0)
                .flex_none()
                .rounded(6.0)
                .bg(if edit_hov { pal.line } else { kgpui::transparent_black() })
                .cursor_pointer()
                .focus_ring(pal.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .whitespace_nowrap()
                .child(
                    kui_ui::text_el(ui, edit_lbl)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(if edit_hov { pal.ink } else { pal.faint })
                )
        );
    }

    var wrap = kui_ui::div(ui)
        .w_full()
        .rounded(8.0)
        .bg(if is_open { pal.side } else { kgpui::transparent_black() })
        .flex_col()
        .child(head_row);

    let phase_id = kui_ui::eid_index(key(base, "ready-row-phase"), row_idx);
    let fold_id = kui_ui::eid_index(key(base, "ready-row-fold"), row_idx);
    let amt = kui::pro_phase(ui, phase_id, is_open, 0.22, 0.18);
    if is_open || amt > 0.002 {
        let detail_el = kui_ui::div(ui)
            .w_full()
            .pt(6.0)
            .pb(8.0)
            .pl(24.0)
            .pr(8.0)
            .child(detail_content);
        wrap = wrap.child(
            kui::pro_fold(ui, fold_id, amt, 42.0, detail_el)
                .id_u64(kui_ui::eid_child(fold_id, "wrap"))
        );
    }

    wrap
}

fn render_step_body(
    s: const OnboardingReadyScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    avail_w: f32,
    shimmer_phase: f32,
    pal: ObwTokens,
) -> kui_ui::El {
    if s.loading {
        let row_w = min(440.0, max(200.0, avail_w));
        return kui_ui::div(ui)
            .id_u64(key(base, "ready-loading"))
            .w_full()
            .max_w(440.0)
            .flex_col()
            .items_center()
            .gap(14.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 4.0, 2.0, shimmer_phase + 0.1))
            .child(kui::pro_skeleton_bar_shimmer(ui, min(240.0, row_w), 26.0, 6.0, shimmer_phase + 0.2))
            .child(kui::pro_skeleton_bar_shimmer(ui, min(290.0, row_w), 14.0, 4.0, shimmer_phase + 0.3))
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(14.0)
                    .flex_col()
                    .gap(10.0)
                    .child(kui::pro_skeleton_bar_shimmer(ui, row_w, 32.0, 6.0, shimmer_phase + 0.4))
                    .child(kui::pro_skeleton_bar_shimmer(ui, row_w, 32.0, 6.0, shimmer_phase + 0.5))
                    .child(kui::pro_skeleton_bar_shimmer(ui, row_w, 32.0, 6.0, shimmer_phase + 0.6))
                    .child(kui::pro_skeleton_bar_shimmer(ui, row_w, 32.0, 6.0, shimmer_phase + 0.7))
                    .child(
                        kui_ui::div(ui)
                            .mt(8.0)
                            .child(kui::pro_skeleton_bar_shimmer(ui, row_w, 36.0, 8.0, shimmer_phase + 0.8))
                    )
            );
    }

    if s.empty {
        let cta_id = key(base, "empty-edit-website");
        let cta_lbl = kui::tr(ui, "Add website source", "添加网站知识来源");
        let cta_hov = ui.is_hovered(cta_id);
        let cta_btn = kui_ui::div(ui)
            .id_u64(cta_id)
            .role(kgpui::Role.Button)
            .aria_label(cta_lbl)
            .tab_index(0)
            .mt(4.0)
            .h(32.0)
            .px_pad(12.0)
            .rounded(7.0)
            .bg(if cta_hov { pal.dark_fill.opacity(0.88) } else { pal.dark_fill })
            .cursor_pointer()
            .focus_ring(pal.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .whitespace_nowrap()
            .child(kui_ui::text_el(ui, cta_lbl).text_size(13.0).font_medium().text_color(pal.on_dark));

        return kui_ui::div(ui)
            .w_full()
            .max_w(440.0)
            .child(
                kui::pro_empty_state(
                    ui,
                    kui::ProIcon.Check,
                    kui::tr(ui, "Assistant setup incomplete", "助手配置尚未完成"),
                    kui::tr(
                        ui,
                        "Add at least one website domain before publishing your assistant.",
                        "发布助手前请至少添加一个网站知识来源。",
                    ),
                ).child(cta_btn)
            );
    }

    // Progress dashes (.ui-obw-steps)
    let total_steps = min(12, max(1, s.steps));
    var steps_bar = kui_ui::div(ui).mb(20.0).flex_row().items_center().gap(4.0);
    for idx in 1..(total_steps + 1) {
        steps_bar = steps_bar.child(render_step_dash(ui, idx <= s.step, pal));
    }

    // Launch readiness checklist progress bar (`pro_spring_bar_keyed`)
    let is_zh = kui::tr(ui, "en", "zh") == "zh";
    let ver_n = verified_count(s);
    let ready_ratio = kui_ui::clamp01(ver_n / 4.0);
    let ready_count_lbl = if is_zh {
        str(ver_n, " / 4 项已确认")
    } else {
        str(ver_n, " of 4 verified")
    };
    let readiness_meter = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Launch checklist", "上线检查清单"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(pal.ink)
                )
                .child(
                    kui_ui::text_el(ui, ready_count_lbl)
                        .text_size(12.0)
                        .text_color(pal.muted)
                )
        )
        .child(
            kui::pro_spring_bar_keyed(
                ui,
                key(base, "ready-progress-bar"),
                ready_ratio,
                pal.green_dot,
                pal.line,
                4.0,
                999.0,
            ).id_u64(key(base, "ready-progress-track"))
        );

    // Row 1: Learns from (with +extra badge and per-domain detail chips)
    let primary_dom = primary_domain_of(s);
    let extra_domains = max(0, s.domains.len - 1);
    var learns_dd = kui_ui::div(ui)
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, primary_dom)
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .font_medium()
                .text_color(pal.ink)
        );
    if extra_domains > 0 {
        learns_dd = learns_dd.child(
            kui_ui::div(ui)
                .h(18.0)
                .px_pad(6.0)
                .flex_none()
                .rounded(5.0)
                .bg(pal.line)
                .flex_row()
                .items_center()
                .whitespace_nowrap()
                .child(
                    kui_ui::text_el(ui, str("+", extra_domains))
                        .text_size(11.0)
                        .line_height(18.0)
                        .text_color(pal.muted)
                )
        );
    }

    var learns_detail = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(6.0);
    for di in 0..s.domains.len {
        learns_detail = learns_detail.child(render_domain_detail_chip(ui, s.domains[di], pal));
    }

    // Row 2: Name (with 3x3 pixel mark + brand/aliases detail)
    let asst_name = s.assistant_name();
    let brand_name = s.resolved_brand();
    let name_dd = kui_ui::div(ui)
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(obw_agent_mark(ui, asst_name, pal.mark))
        .child(
            kui_ui::text_el(ui, asst_name)
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .font_medium()
                .text_color(pal.ink)
        );

    var brand_line: u8[..96] = [];
    push_capped96(brand_line, kui::tr(ui, "Brand", "品牌主名"));
    push_capped96(brand_line, ": ");
    push_capped96(brand_line, brand_name);
    var name_detail = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(6.0)
        .child(kui_ui::text_el(ui, brand_line).text_size(12.0).line_height(18.0).text_color(pal.muted));
    let alias_cap = min(3, s.aliases.len);
    for ai in 0..alias_cap {
        name_detail = name_detail.child(render_alias_detail_chip(ui, s.aliases[ai], pal));
    }

    // Row 3: Voice
    let voice_str = s.voice_summary(ui);
    let voice_dd = kui_ui::text_el(ui, voice_str)
        .min_w_0()
        .truncate()
        .text_size(13.0)
        .font_medium()
        .text_color(pal.ink);
    let voice_detail = kui_ui::text_el(
        ui,
        kui::tr(
            ui,
            "Grounded strictly in your indexed knowledge sources with citations.",
            "严格基于已索引的知识库内容生成带引用出处的回复。",
        ),
    )
        .text_size(12.0)
        .line_height(18.0)
        .text_color(pal.muted);

    // Row 4: Hands over to
    let handover_str = s.handover_summary(ui);
    let has_active_handover = s.has_handover && trim_ws(s.handover_to).len > 0;
    let handover_dd = kui_ui::text_el(ui, handover_str)
        .min_w_0()
        .truncate()
        .text_size(13.0)
        .font_medium()
        .text_color(pal.ink);
    let handover_detail = kui_ui::text_el(
        ui,
        if has_active_handover {
            kui::tr(
                ui,
                "Includes full conversation transcript when confidence is low.",
                "当置信度较低时将自动附上完整对话上下文转交。",
            )
        } else {
            kui::tr(
                ui,
                "Autonomous mode: asks clarifying follow-ups instead of escalating.",
                "独立应答模式：在问题不明确时主动追问确认。",
            )
        },
    )
        .text_size(12.0)
        .line_height(18.0)
        .text_color(pal.muted);

    let row_1 = render_summary_row(
        s, ui, base, 0, "edit-learns",
        kui::tr(ui, "Learns from", "知识来源"),
        learns_dd, learns_detail,
        kui::tr(ui, "Edit learns from", "编辑知识来源"),
        pal,
    );
    let row_2 = render_summary_row(
        s, ui, base, 1, "edit-name",
        kui::tr(ui, "Name", "名称"),
        name_dd, name_detail,
        kui::tr(ui, "Edit name", "编辑名称"),
        pal,
    );
    let row_3 = render_summary_row(
        s, ui, base, 2, "edit-voice",
        kui::tr(ui, "Voice", "语气与长度"),
        voice_dd, voice_detail,
        kui::tr(ui, "Edit voice", "编辑语气与长度"),
        pal,
    );
    let row_4 = render_summary_row(
        s, ui, base, 3, "edit-handover",
        kui::tr(ui, "Hands over to", "转人工至"),
        handover_dd, handover_detail,
        kui::tr(ui, "Edit hands over to", "编辑转人工设置"),
        pal,
    );

    // Starter prompt switcher (`pro_pill_indicator` + `pro_view_transition`)
    let wf_surface = key(base, "starter-wf-strip");
    let wf_sel_id = starter_tab_id(base, s.starter_prompt);
    var wf_strip = kui_ui::div(ui)
        .id_u64(wf_surface)
        .relative()
        .p(2.0)
        .rounded(7.0)
        .bg(pal.line)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(
            kui::pro_pill_indicator(ui, wf_surface, wf_sel_id, 5.0, pal.card, pal.line, false)
                .id_u64(key(base, "starter-wf-pill"))
        );
    for wi in 0..3 {
        let kind = starter_from_index(wi);
        let tid = starter_tab_id(base, kind);
        let on = s.starter_prompt == kind;
        let hov = ui.is_hovered(tid);
        wf_strip = wf_strip.child(render_starter_tab(ui, tid, starter_label(kind, ui), on, hov, pal));
    }

    let desc_tx_id = key(base, "starter-wf-desc-tx");
    let starter_box = kui_ui::div(ui)
        .w_full()
        .p(10.0)
        .rounded(9.0)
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
                    kui_ui::text_el(ui, kui::tr(ui, "Starter prompt", "预设欢迎工作流"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(pal.ink)
                )
                .child(wf_strip)
        )
        .child(
            kui::pro_view_transition(
                ui,
                desc_tx_id,
                starter_index(s.starter_prompt),
                kui_ui::text_el(ui, starter_description(s.starter_prompt, ui))
                    .text_size(12.0)
                    .line_height(17.0)
                    .text_color(pal.muted),
            ).id_u64(kui_ui::eid_child(desc_tx_id, "el"))
        );

    // Open dashboard primary CTA + Copy embed / Share test link
    let go_id = key(base, "open-dashboard");
    let go_hov = ui.is_hovered(go_id);
    let go_lbl = kui::tr(ui, "Open dashboard", "打开控制台");
    let go_btn = kui_ui::div(ui)
        .id_u64(go_id)
        .role(kgpui::Role.Button)
        .aria_label(go_lbl)
        .tab_index(0)
        .w_full()
        .h(36.0)
        .px_pad(14.0)
        .rounded(8.0)
        .bg(if go_hov { pal.dark_fill.opacity(0.88) } else { pal.dark_fill })
        .cursor_pointer()
        .focus_ring(pal.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .gap(6.0)
        .whitespace_nowrap()
        .child(kui_ui::text_el(ui, go_lbl).text_size(13.0).font_medium().text_color(pal.on_dark))
        .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 14.0, pal.on_dark));

    let copy_id = key(base, "copy-embed-btn");
    let copy_hov = ui.is_hovered(copy_id);
    let copy_lbl = kui::tr(ui, "Copy embed", "复制嵌入代码");
    let share_id = key(base, "share-preview-btn");
    let share_hov = ui.is_hovered(share_id);
    let share_lbl = kui::tr(ui, "Share test link", "分享测试链接");

    let secondary_actions = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .id_u64(copy_id)
                .role(kgpui::Role.Button)
                .aria_label(copy_lbl)
                .tab_index(0)
                .flex_1()
                .h(30.0)
                .px_pad(10.0)
                .rounded(7.0)
                .bg(pal.card)
                .border_1()
                .border_color(if copy_hov { pal.line_firm } else { pal.line })
                .focus_ring(pal.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .gap(6.0)
                .whitespace_nowrap()
                .child(kui::pro_icon(ui, kui::ProIcon.Copy, 12.5, pal.faint))
                .child(kui_ui::text_el(ui, copy_lbl).text_size(12.0).font_medium().text_color(pal.ink))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(share_id)
                .role(kgpui::Role.Button)
                .aria_label(share_lbl)
                .tab_index(0)
                .flex_1()
                .h(30.0)
                .px_pad(10.0)
                .rounded(7.0)
                .bg(pal.card)
                .border_1()
                .border_color(if share_hov { pal.line_firm } else { pal.line })
                .focus_ring(pal.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .gap(6.0)
                .whitespace_nowrap()
                .child(kui::pro_icon(ui, kui::ProIcon.Link, 12.5, pal.faint))
                .child(kui_ui::text_el(ui, share_lbl).text_size(12.0).font_medium().text_color(pal.ink))
        );

    kui_ui::div(ui)
        .w_full()
        .max_w(440.0)
        .flex_col()
        .items_center()
        .child(steps_bar)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Your assistant is ready", "你的助手已准备就绪"))
                .text_center()
                .text_size(24.0)
                .line_height(32.0)
                .font_medium()
                .text_color(pal.ink)
        )
        .child(
            kui_ui::div(ui)
                .mt(6.0)
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Here's what it knows. You can change all of it later.",
                            "以下是它已掌握的配置，你随时可以在设置中修改。",
                        ),
                    )
                        .text_center()
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(pal.muted)
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(24.0)
                .flex_col()
                .gap(16.0)
                .child(readiness_meter)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(2.0)
                        .child(row_1)
                        .child(row_2)
                        .child(row_3)
                        .child(row_4)
                )
                .child(starter_box)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_col()
                        .gap(8.0)
                        .child(go_btn)
                        .child(secondary_actions)
                )
        )
}

fn render_dashboard_preview(
    s: const OnboardingReadyScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    preview_left: f32,
    compact_side: bool,
    offset_y: f32,
    pal: ObwTokens,
) -> kui_ui::El {
    let is_flat = s.layout == kui::AppShellLayout.Flat;
    let brand_name = s.resolved_brand();
    let initial = first_alnum_upper(brand_name);
    let asst_name = s.assistant_name();
    let source_count = max(1, s.domains.len);
    let is_zh = kui::tr(ui, "en", "zh") == "zh";
    let source_text = if is_zh {
        str(source_count, " 个来源")
    } else if source_count == 1 {
        str("1 source")
    } else {
        str(source_count, " sources")
    };

    // Sidebar (.ui-obw-side) — 232px wide (52px when compact_side <= 1120px) with 7 nav groups
    var ws_row = kui_ui::div(ui).h(32.0).rounded(8.0).flex_row().items_center();
    if compact_side {
        ws_row = ws_row.justify_center();
    } else {
        ws_row = ws_row.ml(-4.0).mr(-4.0).px_pad(8.0).gap(8.0);
    }
    ws_row = ws_row.child(
        kui_ui::div(ui)
            .size(16.0)
            .flex_none()
            .rounded(4.0)
            .bg(pal.dark_fill)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, initial).text_size(10.0).font_medium().text_color(pal.on_dark))
    );
    if !compact_side {
        ws_row = ws_row
            .child(
                kui_ui::text_el(ui, brand_name)
                    .min_w_0()
                    .truncate()
                    .text_size(13.0)
                    .font_medium()
                    .text_color(pal.ink)
            )
            .child(kui_ui::div(ui).size(4.0).flex_none().rounded_full().bg(pal.faint.opacity(0.6)));
    }

    var side = kui_ui::div(ui)
        .id_u64(key(base, "preview-side"))
        .w(if compact_side { 52.0 } else { 232.0 })
        .flex_none()
        .py_pad(10.0)
        .px_pad(if compact_side { 8.0 } else { 12.0 })
        .flex_col()
        .gap(22.0)
        .child(ws_row);
    if is_flat {
        side = side.bg(pal.side).border_r_1().border_color(pal.line);
    }
    for gi in 0..7 {
        side = side.child(render_side_nav_group(ui, compact_side, SIDE_NAV_STARTS[gi], SIDE_NAV_COUNTS[gi], pal));
    }

    // Live populated tabs (.ui-obw-tabs) with sliding pro_pill_indicator
    let pv_surface = key(base, "ready-pv-tabs");
    let pv_tab_base = key(base, "ready-pv-tab");
    let pv_sel_id = kui_ui::eid_index(pv_tab_base, s.preview_tab);
    var tabs_bar = kui_ui::div(ui)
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
        .child(
            kui::pro_pill_indicator(ui, pv_surface, pv_sel_id, 7.0, pal.side, pal.line_firm, false)
                .id_u64(key(base, "ready-pv-tabs-pill"))
        );
    for ti in 0..4 {
        let tid = kui_ui::eid_index(pv_tab_base, ti);
        let active = s.preview_tab == ti;
        let hov = ui.is_hovered(tid);
        tabs_bar = tabs_bar.child(render_preview_tab(ui, tid, preview_tab_label(ui, ti), active, hov, pal));
    }

    // Live populated KPIs (.ui-obw-kpis: h(82) p(16) gap(12), 12px/18px)
    let kpis_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .gap(12.0)
        .child(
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
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Knowledge", "知识库"))
                        .text_size(12.0)
                        .line_height(12.0)
                        .text_color(pal.muted)
                        .truncate()
                )
                .child(
                    kui_ui::text_el(ui, source_text)
                        .text_size(18.0)
                        .line_height(18.0)
                        .font_medium()
                        .text_color(pal.ink)
                        .truncate()
                )
        )
        .child(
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
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Conversations", "对话量"))
                        .text_size(12.0)
                        .line_height(12.0)
                        .text_color(pal.muted)
                        .truncate()
                )
                .child(
                    kui_ui::text_el(ui, "0")
                        .text_size(18.0)
                        .line_height(18.0)
                        .font_medium()
                        .text_color(pal.ink)
                )
        )
        .child(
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
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Status", "运行状态"))
                        .text_size(12.0)
                        .line_height(12.0)
                        .text_color(pal.muted)
                        .truncate()
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .whitespace_nowrap()
                        .child(kui_ui::div(ui).size(7.0).flex_none().rounded_full().bg(pal.green_dot))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Live", "已上线"))
                                .text_size(18.0)
                                .line_height(18.0)
                                .font_medium()
                                .text_color(pal.ink)
                        )
                )
        );

    // Live assistant card (.ui-obw-agent: h(168) p(16)) with green "Live" badge & synced greeting
    var aka_row = kui_ui::div(ui).h(20.0).flex_row().items_center().gap(6.0);
    if s.aliases.len > 0 {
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
        let cap = min(3, s.aliases.len);
        for ai in 0..cap {
            aka_row = aka_row.child(render_aka_alias_chip(ui, s.aliases[ai], pal));
        }
    } else {
        aka_row = aka_row
            .child(sk_bar(ui, 88.0, 8.0, pal.sk))
            .child(sk_sq_rect(ui, 56.0, 16.0, 5.0, pal.sk));
    }

    let greet_tx_id = key(base, "ready-greet-tx");
    let greeting_buf = starter_greeting(s.starter_prompt, asst_name);
    let greet_bubble = kui_ui::div(ui)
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
        .flex_row()
        .items_center()
        .child(
            kui_ui::text_el(ui, greeting_buf)
                .flex_1()
                .min_w_0()
                .text_size(13.0)
                .line_height(20.0)
                .text_color(pal.ink)
        );

    let agent_card = kui_ui::div(ui)
        .id_u64(key(base, "preview-agent-card"))
        .w_full()
        .h(168.0)
        .p(16.0)
        .rounded(10.0)
        .border_1()
        .border_color(pal.line)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .h(28.0)
                .max_w(420.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(obw_agent_mark(ui, asst_name, pal.mark))
                .child(
                    kui_ui::text_el(ui, asst_name)
                        .min_w_0()
                        .truncate()
                        .text_size(13.0)
                        .font_medium()
                        .text_color(pal.ink)
                )
                .child(
                    kui_ui::div(ui)
                        .ml(2.0)
                        .h(18.0)
                        .px_pad(6.0)
                        .flex_none()
                        .rounded(5.0)
                        .bg(pal.green_soft)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .whitespace_nowrap()
                        .child(kui_ui::div(ui).size(5.0).flex_none().rounded_full().bg(pal.green_ink))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Live", "已上线"))
                                .text_size(11.0)
                                .font_medium()
                                .text_color(pal.green_ink)
                        )
                )
        )
        .child(
            kui::pro_view_transition(ui, greet_tx_id, starter_index(s.starter_prompt), greet_bubble)
                .id_u64(kui_ui::eid_child(greet_tx_id, "el"))
        )
        .child(aka_row);

    let knowledge_card = render_knowledge_table(ui, base, s, pal);
    let conv_chart = render_conversations_chart(ui, base, pal);

    let pv_body_tx_id = key(base, "ready-pv-body-tx");
    let body_stack = kui_ui::div(ui)
        .w_full()
        .pt(20.0)
        .pb(40.0)
        .px_pad(16.0)
        .flex_col()
        .gap(28.0)
        .child(kpis_row)
        .child(render_section(ui, kui::tr(ui, "Your assistant", "你的助手"), agent_card, pal))
        .child(render_section(ui, kui::tr(ui, "Conversations", "对话量"), conv_chart, pal))
        .child(render_section(ui, kui::tr(ui, "Knowledge", "知识库"), knowledge_card, pal));

    let content = kui::pro_view_transition(ui, pv_body_tx_id, s.preview_tab, body_stack)
        .id_u64(kui_ui::eid_child(pv_body_tx_id, "el"));

    var body = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .child(render_body_top_bar(ui, pal))
        .child(tabs_bar)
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

    // 190px bottom fade matching linear-gradient(180deg, transparent 0%, pal.bg 90%)
    let bottom_fade = kui_ui::div(ui)
        .id_u64(key(base, "preview-bottom-fade"))
        .absolute()
        .bottom(0.0)
        .left(0.0)
        .right(0.0)
        .h(190.0)
        .flex_col()
        .child(kui_ui::div(ui).w_full().h(171.0).bg_gradient(pal.bg.opacity(0.0), pal.bg, 1.5707963))
        .child(kui_ui::div(ui).w_full().h(19.0).bg(pal.bg));

    kui_ui::div(ui)
        .id_u64(key(base, "dashboard-preview"))
        .absolute()
        .top(56.0)
        .bottom(0.0)
        .left(preview_left)
        .right(0.0)
        .pl(8.0)
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "preview-glide"))
                .mt(24.0 + offset_y)
                .w_full()
                .child(win)
        )
        .child(bottom_fade)
}

// --- Event Handling & Main Render ---

fn handle_interactions(s: OnboardingReadyScreen&, ui: kui_ui::Ui&, base: u64) {
    // Top bar & Footer actions
    if ui.was_clicked(key(base, "back")) {
        s.emit_event(OnboardingReadyEvent.Back);
    }
    if ui.was_clicked(key(base, "logout")) {
        s.emit_event(OnboardingReadyEvent.Logout);
    }
    if ui.was_clicked(key(base, "terms")) {
        s.emit_event(OnboardingReadyEvent.OpenLegal { target: buf32("terms") });
    }
    if ui.was_clicked(key(base, "privacy")) {
        s.emit_event(OnboardingReadyEvent.OpenLegal { target: buf32("privacy") });
    }

    // Empty state CTA
    if ui.was_clicked(key(base, "empty-edit-website")) {
        s.empty = false;
        s.edit_step(OnboardingEditStep.Website);
    }

    // Summary row checkboxes & expandable rows
    let chk_base = key(base, "ready-chk");
    let exp_base = key(base, "ready-exp");
    for row_idx in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(chk_base, row_idx)) {
            s.verified_checks[row_idx] = !s.verified_checks[row_idx];
        }
        if ui.was_clicked(kui_ui::eid_index(exp_base, row_idx)) {
            s.expanded_row = if s.expanded_row == row_idx { -1 } else { row_idx };
        }
    }

    // Distinct Edit buttons routing to Website / Brand / Tone
    if ui.was_clicked(key(base, "edit-learns")) {
        s.edit_step(OnboardingEditStep.Website);
    }
    if ui.was_clicked(key(base, "edit-name")) {
        s.edit_step(OnboardingEditStep.Brand);
    }
    if ui.was_clicked(key(base, "edit-voice")) {
        s.edit_step(OnboardingEditStep.Tone);
    }
    if ui.was_clicked(key(base, "edit-handover")) {
        s.edit_step(OnboardingEditStep.Tone);
    }

    // Starter prompt tabs
    if ui.was_clicked(key(base, "starter-wf-support")) {
        s.starter_prompt = StarterPromptKind.Support;
    }
    if ui.was_clicked(key(base, "starter-wf-pricing")) {
        s.starter_prompt = StarterPromptKind.Pricing;
    }
    if ui.was_clicked(key(base, "starter-wf-docs")) {
        s.starter_prompt = StarterPromptKind.Docs;
    }

    // Preview tabs
    let pv_tab_base = key(base, "ready-pv-tab");
    for ti in 0..4 {
        if ui.was_clicked(kui_ui::eid_index(pv_tab_base, ti)) {
            s.preview_tab = ti;
        }
    }

    // Primary CTA (`Open dashboard`)
    let go_id = key(base, "open-dashboard");
    let go_clicked = ui.was_clicked(go_id);
    if go_clicked {
        s.finish();
    }

    // Secondary clipboard actions (`Copy embed` & `Share test link`)
    if ui.was_clicked(key(base, "copy-embed-btn")) {
        let dom = primary_domain_of(s);
        var snippet: u8[..256] = [];
        push_capped256(snippet, "<script src=\"https://cdn.kui.dev/widget.js\" data-domain=\"");
        push_capped256(snippet, dom);
        push_capped256(snippet, "\" defer></script>");
        let _ = kui::clipboard_write(ui, snippet);
        s.show_toast(kui::tr(
            ui,
            "Widget snippet copied to clipboard",
            "嵌入代码已复制到剪贴板",
        ));
    }
    if ui.was_clicked(key(base, "share-preview-btn")) {
        let dom = primary_domain_of(s);
        var share_url: u8[..256] = [];
        push_capped256(share_url, "https://app.kui.dev/preview/");
        push_capped256(share_url, dom);
        let _ = kui::clipboard_write(ui, share_url);
        s.show_toast(kui::tr(
            ui,
            "Preview link copied to clipboard",
            "预览链接已复制到剪贴板",
        ));
    }

    // Root `Enter` shortcut triggers `finish()` when not loading/empty and no other button consumed activation
    if !s.loading && !s.empty && !go_clicked && ui.clicked_eid == 0 {
        if ui.key_pressed_named("Return") || ui.key_pressed_named("Enter") || ui.key_pressed_named("enter") {
            s.finish();
        }
    }
}

fn render(s: OnboardingReadyScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let pal = resolve_tokens(ui.dark_mode);
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();

    if s.opened_at < 0.0 {
        s.opened_at = now;
    }

    // Process clicks and keyboard shortcuts before painting so state updates never lag 1 frame
    handle_interactions(s, ui, base);

    // One-time auto-focus on `Open dashboard` CTA when enabled
    if s.auto_focus && !s.did_auto_focus && !s.loading && !s.empty {
        s.did_auto_focus = true;
        ui.set_focus(key(base, "open-dashboard"), false);
    }

    // Smooth 420ms intro glide `-44px -> 0px`
    let elapsed_ms = max(0.0, ((now - s.opened_at) * 1000.0) as f32);
    var offset_y: f32 = 0.0;
    if !rm && elapsed_ms < 420.0 {
        ui.request_animation_frame();
        let glide_t = kui::pro_ease(elapsed_ms / 420.0);
        offset_y = -44.0 * (1.0 - glide_t);
    }

    // Loading skeleton shimmer clock
    var shimmer_phase: f32 = 0.0;
    if s.loading && !rm {
        ui.request_animation_frame();
        shimmer_phase = ((now % 1.8) / 1.8) as f32;
    }

    let container_w = ui.viewport_w;
    let narrow = container_w < 740.0;
    let compact_side = container_w <= 1120.0;
    let split_ratio: f32 = if container_w < 1040.0 { 0.48 } else { 0.50 };
    let left_pad: f32 = if narrow { 20.0 } else if container_w < 980.0 { 24.0 } else { 40.0 };
    let preview_left = round(container_w * split_ratio);
    let left_avail_w = (if narrow { container_w } else { preview_left }) - left_pad * 2.0;

    let top_bar = render_top_bar(s, ui, base, narrow, pal);
    let step_body = render_step_body(s, ui, base, left_avail_w, shimmer_phase, pal);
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
        root = root.child(render_dashboard_preview(s, ui, base, preview_left, compact_side, offset_y, pal));
    }

    let left_col = kui_ui::div(ui)
        .id_u64(key(base, "ready-left-col"))
        .flex_1()
        .min_h_0()
        .w_pct(if narrow { 1.0 } else { split_ratio })
        .px_pad(left_pad)
        .py_pad(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .child(step_body);

    root = root.child(top_bar).child(left_col).child(footer);

    if s.toast_msg.len > 0 {
        root = root.child(kui::pro_timed_toast(ui, key(base, "ready-toast"), s.toast_timer, s.toast_msg));
    }

    root
}

// Session-isolated demo previews across up to 16 concurrent slots.
var previews: OnboardingReadyScreen[16] = [OnboardingReadyScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("onboarding-ready:preview") {
        s = new("onboarding-ready");
    }
    s.render(ui)
}
