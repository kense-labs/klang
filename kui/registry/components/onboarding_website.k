// OnboardingWebsiteScreen — Split-screen website onboarding step (Step 1 of 4)
// with domain chips, responsive multi-lobe ambient aura, and live glided Knowledge dashboard preview.
// Faithful 1:1 pure-K source-to-source port of KUI registry/src/components/onboarding_website.rs.

namespace kui_onboarding_website;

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

// --- Authoritative Inline SVG Artwork & Chart Data (verbatim from onboarding_website.rs) ---

const LUMEN_MARK_SVG: const u8[:] = "<path d=\"M10.5 2.5H19C20.3807 2.5 21.5 3.61929 21.5 5V13.5C21.5 14.8807 20.3807 16 19 16H16V19C16 20.3807 14.8807 21.5 13.5 21.5H5C3.61929 21.5 2.5 20.3807 2.5 19V10.5C2.5 9.11929 3.61929 8 5 8H8V5C8 3.61929 9.11929 2.5 10.5 2.5ZM9.25 9.25V13.5C9.25 14.1904 9.80964 14.75 10.5 14.75H14.75V10.5C14.75 9.80964 14.1904 9.25 13.5 9.25H9.25Z\" fill=\"currentColor\"></path>";

const LOGOUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

const HELP_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></circle><path d=\"M9.5 9.5C9.5 8.11929 10.6193 7 12 7C13.3807 7 14.5 8.11929 14.5 9.5C14.5 10.3569 14.0689 11.1131 13.4117 11.5636C12.7283 12.0319 12 12.6716 12 13.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path><path d=\"M12.125 16.75H12M12.25 16.75C12.25 16.8881 12.1381 17 12 17C11.8619 17 11.75 16.8881 11.75 16.75C11.75 16.6119 11.8619 16.5 12 16.5C12.1381 16.5 12.25 16.6119 12.25 16.75Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.6\"></path>";

const CHART_BARS: f32[28] = [
    0.34, 0.43, 0.38, 0.51, 0.46, 0.60, 0.53, 0.45, 0.64, 0.70, 0.62, 0.74, 0.68, 0.55,
    0.64, 0.76, 0.83, 0.74, 0.66, 0.79, 0.87, 0.81, 0.72, 0.85, 0.91, 0.83, 0.95, 0.89,
];

const MAX_DOMAINS: i64 = 16;

// --- Public Types & Events (1:1 parity with onboarding_website.rs) ---

enum OnboardingWebsiteLayout {
    Inset,
    Flat,
}

enum OnboardingWebsiteEvent {
    DomainAdded { domain: u8[..256] },
    DomainRemoved { domain: u8[..256] },
    DomainsChanged { domains_csv: u8[..512], count: i64 },
    Continue { domains_csv: u8[..512], count: i64 },
    Back,
    Logout,
    OpenLegal { title: u8[..32] },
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
    focus: kgpui::Hsla,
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
            focus: kui_ui::rgba(0x4d8dffcc),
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
        focus: kui_ui::rgba(0x0060e2b3),
    }
}

struct OnboardingWebsiteScreen {
    id_str: const u8[:] = "onboarding-website",
    email: u8[..128] = [],
    product: u8[..64] = [],
    layout: OnboardingWebsiteLayout = OnboardingWebsiteLayout.Inset,
    step: i64 = 1,
    steps: i64 = 4,
    show_back: bool = false,
    auto_focus: bool = false,
    did_auto_focus: bool = false,
    auto_type: u8[..128] = [],
    auto_type_stopped: bool = false,
    loading: bool = false,
    empty: bool = false,
    domains: u8[..256][..16] = [],
    invalid_kind: i64 = 0,
    last_invalid_kind: i64 = 0,
    invalid_error: u8[..128] = [],
    last_invalid_error: u8[..128] = [],
    crawl_details_open: bool = true,
    domain_editor: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.InlineSingle, .. },
    editor_focused: bool = false,
    started_at: f64 = -1.0,
    last_domain_anim: f64 = -1.0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    toast_message: u8[..128] = [],
    events: OnboardingWebsiteEvent[..16] = [],
}

// --- Pure String, Domain, and Buffer Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn buf32(s: const u8[:]) -> u8[..32] {
    var out: u8[..32] = [];
    var n = min(s.len, 32);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    var n = min(s.len, 64);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    var n = min(s.len, 128);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    var n = min(s.len, 256);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn is_ws_ascii(b: u8) -> bool {
    b == ' ' || b == '\t' || b == '\n' || b == '\r' || b == 11 || b == 12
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

fn ascii_eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if to_lower_ascii(a[i]) != to_lower_ascii(b[i]) { return false; }
    }
    true
}

fn starts_with_lit(s: const u8[:], prefix: const u8[:]) -> bool {
    if s.len < prefix.len { return false; }
    for i in 0..prefix.len {
        if s[i] != prefix[i] { return false; }
    }
    true
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && is_ws_ascii(s[lo]) { lo += 1; }
    while hi > lo && is_ws_ascii(s[hi - 1]) { hi -= 1; }
    s[lo..hi]
}

// Normalize user-entered URL or hostname input to a bare lowercase domain.
// Exact 1:1 port of onboarding_website.rs `normalize_domain`.
fn normalize_domain(raw: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    var lo: i64 = 0;
    var hi: i64 = raw.len;
    while lo < hi && is_ws_ascii(raw[lo]) { lo += 1; }
    while hi > lo && is_ws_ascii(raw[hi - 1]) { hi -= 1; }
    while lo < hi && (raw[lo] == ',' || raw[lo] == ';') { lo += 1; }
    while hi > lo && (raw[hi - 1] == ',' || raw[hi - 1] == ';') { hi -= 1; }
    while lo < hi && is_ws_ascii(raw[lo]) { lo += 1; }
    while hi > lo && is_ws_ascii(raw[hi - 1]) { hi -= 1; }
    if lo >= hi { return out; }

    var lower: u8[>..] = [];
    for i in lo..hi {
        lower.push(to_lower_ascii(raw[i]));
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

    // Strip userinfo `@` only when preceded by a scheme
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
    if colon_last >= start && colon_last + 1 < end {
        var all_digits = true;
        for i in (colon_last + 1)..end {
            if !is_digit_ascii(lower[i]) {
                all_digits = false;
                break;
            }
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

    let copy_len = min(end - start, 256);
    if copy_len > 0 {
        out.append(lower[start..(start + copy_len)]);
    }
    out
}

// Validate whether `domain` (after `normalize_domain`) is a well-formed DNS hostname.
// Exact 1:1 port of onboarding_website.rs `is_valid_domain` (253 max len, 63 label max, punycode `xn--` TLD).
fn is_valid_domain(domain: const u8[:]) -> bool {
    if domain.len == 0 || domain.len > 253 {
        return false;
    }
    var dot_count: i64 = 0;
    var label_len: i64 = 0;
    var last_dot: i64 = -1;
    for i in 0..domain.len {
        let c = domain[i];
        if is_ws_ascii(c) || c == '@' || c == '/' || c == ':' {
            return false;
        }
        if c == '.' {
            if label_len == 0 || label_len > 63 { return false; }
            if domain[i - 1] == '-' { return false; }
            dot_count += 1;
            label_len = 0;
            last_dot = i;
        } else {
            if label_len == 0 && c == '-' { return false; }
            if !is_alnum_ascii(c) && c != '-' { return false; }
            label_len += 1;
        }
    }
    if dot_count < 1 || label_len == 0 || label_len > 63 {
        return false;
    }
    if domain[domain.len - 1] == '-' {
        return false;
    }
    let tld = domain[(last_dot + 1)..domain.len];
    if starts_with_lit(tld, "xn--") {
        let puny = tld[4..tld.len];
        if puny.len < 2 { return false; }
        for i in 0..puny.len {
            if !is_alnum_ascii(puny[i]) && puny[i] != '-' { return false; }
        }
        return true;
    }
    if tld.len < 2 { return false; }
    for i in 0..tld.len {
        if !is_alpha_ascii(tld[i]) { return false; }
    }
    true
}

fn infer_source_kind(ui: const kui_ui::Ui&, domain: const u8[:]) -> const u8[:] {
    if starts_with_lit(domain, "docs.") || starts_with_lit(domain, "dev.") || starts_with_lit(domain, "developer.") {
        return kui::tr(ui, "Docs", "文档站");
    }
    if starts_with_lit(domain, "help.") || starts_with_lit(domain, "support.") || starts_with_lit(domain, "kb.") {
        return kui::tr(ui, "Help center", "帮助中心");
    }
    kui::tr(ui, "Website", "官网")
}

// Derive a capitalized workspace title from a normalized domain (including `developer.`).
fn derive_brand_title(domain: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    if domain.len == 0 {
        out.append("Workspace");
        return out;
    }
    var first_dot: i64 = -1;
    var second_dot: i64 = -1;
    for i in 0..domain.len {
        if domain[i] == '.' {
            if first_dot < 0 { first_dot = i; }
            else if second_dot < 0 { second_dot = i; }
        }
    }
    var lo: i64 = 0;
    var hi: i64 = if first_dot > 0 { first_dot } else { domain.len };
    if second_dot > first_dot {
        let first_lbl = domain[0..first_dot];
        if first_lbl == "docs"
            || first_lbl == "help"
            || first_lbl == "support"
            || first_lbl == "dev"
            || first_lbl == "developer"
            || first_lbl == "kb"
            || first_lbl == "blog"
            || first_lbl == "app"
        {
            lo = first_dot + 1;
            hi = second_dot;
        }
    }
    if lo < hi {
        out.push(to_upper_ascii(domain[lo]));
        for i in (lo + 1)..hi {
            if out.len < 64 { out.push(domain[i]); }
        }
    } else {
        out.append("Workspace");
    }
    out
}

fn domain_page_estimate(domain: const u8[:]) -> i64 {
    var h: u32 = 19;
    for i in 0..domain.len {
        h = h * 31 + domain[i];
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

fn domains_csv_buf(s: const OnboardingWebsiteScreen&) -> u8[..512] {
    var out: u8[..512] = [];
    for i in 0..s.domains.len {
        if i > 0 && out.len < 512 { out.push(','); }
        let d = s.domains[i];
        let rem = 512 - out.len;
        let take = min(d.len, rem);
        if take > 0 { out.append(d[0..take]); }
    }
    out
}

fn domains_key_hash(s: const OnboardingWebsiteScreen&) -> i64 {
    let csv = domains_csv_buf(s);
    if csv.len == 0 { return 0; }
    kui_ui::eid_hash(csv) as i64
}

// --- Constructor, Builders, Accessors, & Mutators ---

fn new(id_name: const u8[:] = "onboarding-website") -> OnboardingWebsiteScreen {
    let base = kui_ui::eid_hash(id_name);
    var s = OnboardingWebsiteScreen {
        id_str: id_name,
        email: buf128("alex@northwind.com"),
        product: buf64("Lumen"),
        layout: OnboardingWebsiteLayout.Inset,
        step: 1,
        steps: 4,
        show_back: false,
        auto_focus: false,
        did_auto_focus: false,
        auto_type: [],
        auto_type_stopped: false,
        loading: false,
        empty: false,
        domains: [],
        invalid_kind: 0,
        last_invalid_kind: 0,
        invalid_error: [],
        last_invalid_error: [],
        crawl_details_open: true,
        domain_editor: kui::Editor {
            id: key(base, "domain-editor"),
            mode: kui::InputMode.InlineSingle,
            placeholder: "northwind.com",
            ..
        },
        editor_focused: false,
        started_at: -1.0,
        last_domain_anim: -1.0,
        toast_timer: kui::ProToastTimer {},
        toast_message: [],
        events: [],
    };
    s
}

fn with_email(s_in: OnboardingWebsiteScreen, email: const u8[:]) -> OnboardingWebsiteScreen {
    var s = s_in;
    s.email = buf128(email);
    s
}

fn with_product(s_in: OnboardingWebsiteScreen, product: const u8[:]) -> OnboardingWebsiteScreen {
    var s = s_in;
    s.product = buf64(product);
    s
}

fn with_layout(s_in: OnboardingWebsiteScreen, layout: OnboardingWebsiteLayout) -> OnboardingWebsiteScreen {
    var s = s_in;
    s.layout = layout;
    s
}

fn with_step(s_in: OnboardingWebsiteScreen, step: i64, steps: i64) -> OnboardingWebsiteScreen {
    var s = s_in;
    let total = max(1, steps);
    s.steps = total;
    s.step = min(total, max(1, step));
    s
}

fn with_show_back(s_in: OnboardingWebsiteScreen, show_back: bool) -> OnboardingWebsiteScreen {
    var s = s_in;
    s.show_back = show_back;
    s
}

fn with_domains(s_in: OnboardingWebsiteScreen, list: const (const u8[:])[:]) -> OnboardingWebsiteScreen {
    var s = s_in;
    s.domains.resize(0);
    for i in 0..list.len {
        let norm = normalize_domain(list[i]);
        if is_valid_domain(norm) && s.domains.len < MAX_DOMAINS {
            var dup = false;
            for j in 0..s.domains.len {
                if ascii_eq_ci(s.domains[j], norm) {
                    dup = true;
                    break;
                }
            }
            if !dup {
                s.domains.push(norm);
            }
        }
    }
    s
}

fn with_auto_focus(s_in: OnboardingWebsiteScreen, auto_focus: bool) -> OnboardingWebsiteScreen {
    var s = s_in;
    s.auto_focus = auto_focus;
    s.did_auto_focus = false;
    s
}

fn with_auto_type(s_in: OnboardingWebsiteScreen, sample: const u8[:]) -> OnboardingWebsiteScreen {
    var s = s_in;
    s.auto_type = buf128(sample);
    s.auto_type_stopped = false;
    s
}

fn with_loading(s_in: OnboardingWebsiteScreen, loading: bool) -> OnboardingWebsiteScreen {
    var s = s_in;
    s.loading = loading;
    s
}

fn with_empty(s_in: OnboardingWebsiteScreen, empty: bool) -> OnboardingWebsiteScreen {
    var s = s_in;
    s.empty = empty;
    s
}

fn set_loading(s: OnboardingWebsiteScreen&, loading: bool) {
    s.loading = loading;
}

fn is_loading(s: const OnboardingWebsiteScreen&) -> bool {
    s.loading
}

fn set_empty(s: OnboardingWebsiteScreen&, empty: bool) {
    s.empty = empty;
}

fn is_empty(s: const OnboardingWebsiteScreen&) -> bool {
    s.empty
}

fn domains(s: const OnboardingWebsiteScreen&) -> const u8[..256][:] {
    s.domains
}

fn invalid_message(s: const OnboardingWebsiteScreen&) -> const u8[:] {
    s.invalid_error
}

fn has_invalid_message(s: const OnboardingWebsiteScreen&) -> bool {
    s.invalid_error.len > 0
}

fn placeholder_domain(s: const OnboardingWebsiteScreen&) -> u8[..256] {
    var at_idx: i64 = -1;
    for i in 0..s.email.len {
        if s.email[i] == '@' {
            at_idx = i;
            break;
        }
    }
    if at_idx >= 0 && at_idx + 1 < s.email.len {
        let host = s.email[(at_idx + 1)..s.email.len];
        let clean = normalize_domain(host);
        if is_valid_domain(clean) {
            return clean;
        }
    }
    buf256("northwind.com")
}

fn emit_event(s: OnboardingWebsiteScreen&, ev: OnboardingWebsiteEvent) {
    if s.events.len >= 16 {
        for i in 0..15 {
            s.events[i] = s.events[i + 1];
        }
        s.events[15] = ev;
    } else {
        s.events.push(ev);
    }
}

fn clear_events(s: OnboardingWebsiteScreen&) {
    s.events.resize(0);
}

fn show_toast(s: OnboardingWebsiteScreen&, msg: const u8[:]) {
    s.toast_message = buf128(msg);
    s.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs(), paused: 0.0, hover_start: -1.0 };
}

fn clear_error(s: OnboardingWebsiteScreen&) {
    s.invalid_kind = 0;
    s.invalid_error.resize(0);
}

fn set_error_kind(s: OnboardingWebsiteScreen&, kind: i64, zh: bool) {
    s.invalid_kind = kind;
    s.last_invalid_kind = kind;
    let msg: const u8[:] = if kind == 1 {
        if zh {
            "请输入有效域名，例如 northwind.com 或 docs.northwind.com"
        } else {
            "Enter a valid domain like northwind.com or docs.northwind.com"
        }
    } else {
        if zh {
            "请先添加至少一个公司网站域名后再继续。"
        } else {
            "Add your company website domain to continue."
        }
    };
    s.invalid_error = buf128(msg);
    s.last_invalid_error = buf128(msg);
}

fn try_add_domain(s: OnboardingWebsiteScreen&, raw: const u8[:], zh: bool = false) -> u8[..256], bool {
    let use_zh = zh || kui::ui_language() == kui::UiLanguage.Chinese;
    let norm = normalize_domain(raw);
    if norm.len == 0 || !is_valid_domain(norm) {
        s.set_error_kind(1, use_zh);
        return buf256(""), false;
    }
    s.clear_error();
    for i in 0..s.domains.len {
        if ascii_eq_ci(s.domains[i], norm) {
            return s.domains[i], true;
        }
    }
    if s.domains.len >= MAX_DOMAINS {
        return buf256(""), false;
    }
    s.domains.push(norm);
    s.last_domain_anim = kui_ui::now_secs();
    let csv = domains_csv_buf(s);
    s.emit_event(OnboardingWebsiteEvent.DomainAdded { domain: norm });
    s.emit_event(OnboardingWebsiteEvent.DomainsChanged { domains_csv: csv, count: s.domains.len });
    return norm, true;
}

fn remove_domain(s: OnboardingWebsiteScreen&, index: i64) -> u8[..256], bool {
    if index < 0 || index >= s.domains.len {
        return buf256(""), false;
    }
    let removed = s.domains[index];
    for i in index..(s.domains.len - 1) {
        s.domains[i] = s.domains[i + 1];
    }
    s.domains.resize(s.domains.len - 1);
    s.clear_error();
    s.last_domain_anim = kui_ui::now_secs();
    let csv = domains_csv_buf(s);
    s.emit_event(OnboardingWebsiteEvent.DomainRemoved { domain: removed });
    s.emit_event(OnboardingWebsiteEvent.DomainsChanged { domains_csv: csv, count: s.domains.len });
    return removed, true;
}

fn pop_last_domain(s: OnboardingWebsiteScreen&) -> u8[..256], bool {
    if s.domains.len == 0 {
        return buf256(""), false;
    }
    s.remove_domain(s.domains.len - 1)
}

fn submit_continue(s: OnboardingWebsiteScreen&, zh: bool = false) -> bool {
    let use_zh = zh || kui::ui_language() == kui::UiLanguage.Chinese;
    let draft_trimmed = trim_ws(s.domain_editor.value);
    if draft_trimmed.len > 0 {
        let tok = buf256(draft_trimmed);
        let _, ok = s.try_add_domain(tok, use_zh);
        if !ok {
            return false;
        }
        s.domain_editor.set_text("");
    }
    if s.domains.len == 0 {
        s.set_error_kind(2, use_zh);
        return false;
    }
    s.clear_error();
    let csv = domains_csv_buf(s);
    s.emit_event(OnboardingWebsiteEvent.Continue { domains_csv: csv, count: s.domains.len });
    true
}

// --- Input & Interaction Handling (always runs BEFORE rendering to eliminate 1-frame staleness) ---

fn key_down_is(ui: const kui_ui::Ui&, a: const u8[:], b: const u8[:]) -> bool {
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == a || k == b { return true; }
        }
    }
    false
}

fn slash_shortcut_pressed(ui: const kui_ui::Ui&) -> bool {
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev) == "/" {
            return true;
        }
        if ev.kind == kui_ui::UiEventKind.TextInput && ev.codepoint == '/' {
            return true;
        }
    }
    false
}

fn has_text_input_event(ui: const kui_ui::Ui&) -> bool {
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.TextInput { return true; }
    }
    false
}

fn count_backspace_keydowns(ui: const kui_ui::Ui&) -> i64 {
    var n: i64 = 0;
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == "Backspace" || k == "backspace" { n += 1; }
        }
    }
    n
}

fn update_interactions(s: OnboardingWebsiteScreen&, ui: kui_ui::Ui&, base: u64, reduced: bool) {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let ed_id = key(base, "domain-editor");
    if s.domain_editor.id != ed_id {
        s.domain_editor.id = ed_id;
    }
    if s.started_at < 0.0 {
        s.started_at = kui_ui::now_secs();
    }

    if s.auto_focus && !s.did_auto_focus {
        s.did_auto_focus = true;
        ui.set_focus(ed_id, false);
    }

    // Top bar & footer chrome actions
    if s.show_back && ui.was_clicked(key(base, "top-back")) {
        s.emit_event(OnboardingWebsiteEvent.Back);
        s.show_toast(kui::tr(ui, "Returning to previous step", "正在返回上一步"));
    }
    if ui.was_clicked(key(base, "logout-btn")) {
        s.emit_event(OnboardingWebsiteEvent.Logout);
        if is_zh {
            s.show_toast(str("已退出 ", s.email));
        } else {
            s.show_toast(str("Signed out of ", s.email));
        }
    }
    if ui.was_clicked(key(base, "foot-terms")) {
        s.emit_event(OnboardingWebsiteEvent.OpenLegal { title: buf32("Terms") });
        if is_zh {
            s.show_toast(str(s.product, " 服务条款"));
        } else {
            s.show_toast(str(s.product, " Terms of Service"));
        }
    }
    if ui.was_clicked(key(base, "foot-privacy")) {
        s.emit_event(OnboardingWebsiteEvent.OpenLegal { title: buf32("Privacy") });
        if is_zh {
            s.show_toast(str(s.product, " 隐私政策"));
        } else {
            s.show_toast(str(s.product, " Privacy Policy"));
        }
    }

    // Empty-state primary CTA
    if !s.loading && s.empty {
        if ui.was_clicked(key(base, "empty-start")) {
            s.empty = false;
            ui.set_focus(ed_id, false);
            ui.request_animation_frame();
        }
        s.editor_focused = ui.is_focused(ed_id);
        return;
    }

    if s.loading {
        s.editor_focused = ui.is_focused(ed_id);
        return;
    }

    // Global keyboard shortcuts & persistent domain editor input
    let was_focused = ui.is_focused(ed_id);
    let was_empty = s.domain_editor.value.len == 0;
    var focused_by_slash = false;

    if !was_focused && slash_shortcut_pressed(ui) {
        ui.set_focus(ed_id, true);
        focused_by_slash = true;
    } else if was_focused && was_empty && s.domains.len > 0 && !has_text_input_event(ui) {
        let bs_count = count_backspace_keydowns(ui);
        if bs_count > 0 {
            s.auto_type_stopped = true;
            for _ in 0..bs_count {
                if s.domains.len > 0 {
                    let _, _ = s.pop_last_domain();
                }
            }
            ui.request_animation_frame();
        }
    }

    var ed_ev = kui::EditEvent.None;
    if !focused_by_slash {
        ed_ev = kui::edit_input(s.domain_editor, ui);
        if was_focused && ed_ev == kui::EditEvent.None && key_down_is(ui, "Enter", "enter") {
            ed_ev = kui::EditEvent.Submitted;
        }
    }

    if ed_ev == kui::EditEvent.Changed {
        s.auto_type_stopped = true;
        let val = buf256(s.domain_editor.value);
        if val.len > 0 && (val[val.len - 1] == ',' || val[val.len - 1] == ' ') {
            var end = val.len;
            while end > 0 && (val[end - 1] == ',' || val[end - 1] == ' ') {
                end -= 1;
            }
            let token_slice = trim_ws(val[0..end]);
            if token_slice.len == 0 {
                s.domain_editor.set_text("");
            } else {
                let token = buf256(token_slice);
                let _, added_ok = s.try_add_domain(token, is_zh);
                if added_ok {
                    s.domain_editor.set_text("");
                } else {
                    s.domain_editor.set_text(token);
                }
            }
        } else if s.invalid_error.len > 0 {
            s.clear_error();
        }
        ui.request_animation_frame();
    } else if ed_ev == kui::EditEvent.Submitted {
        s.auto_type_stopped = true;
        let trimmed = trim_ws(s.domain_editor.value);
        if trimmed.len == 0 {
            if s.submit_continue(is_zh) {
                s.show_toast(kui::tr(ui, "Domains saved — continuing to brand setup", "域名已保存，正在进入品牌设置"));
            }
        } else {
            let tok = buf256(trimmed);
            let _, added_ok = s.try_add_domain(tok, is_zh);
            if added_ok {
                s.domain_editor.set_text("");
            }
        }
        ui.request_animation_frame();
    } else if ed_ev == kui::EditEvent.Cancelled {
        if s.invalid_error.len > 0 {
            s.clear_error();
            ui.request_animation_frame();
        }
    }

    // Root Escape dismisses validation error even when editor is blurred
    if s.invalid_error.len > 0 && key_down_is(ui, "Escape", "escape") {
        s.clear_error();
        ui.request_animation_frame();
    }

    // `+` Add button
    if ui.was_clicked(key(base, "add-domain")) {
        let trimmed = trim_ws(s.domain_editor.value);
        if trimmed.len > 0 {
            s.auto_type_stopped = true;
            let tok = buf256(trimmed);
            let _, added_ok = s.try_add_domain(tok, is_zh);
            if added_ok {
                s.domain_editor.set_text("");
            }
            ui.request_animation_frame();
        }
    }

    // `->` Continue button
    if ui.was_clicked(key(base, "continue-btn")) {
        s.auto_type_stopped = true;
        if s.submit_continue(is_zh) {
            s.show_toast(kui::tr(ui, "Domains saved — continuing to brand setup", "域名已保存，正在进入品牌设置"));
        }
        ui.request_animation_frame();
    }

    // Chip remove buttons (processed BEFORE rendering chips & right preview!)
    let rm_base = key(base, "rm-dom");
    var rm_idx: i64 = -1;
    for ci in 0..s.domains.len {
        if ui.was_clicked(kui_ui::eid_index(rm_base, ci)) {
            rm_idx = ci;
            break;
        }
    }
    if rm_idx >= 0 {
        let _, _ = s.remove_domain(rm_idx);
        ui.request_animation_frame();
    }

    // Crawl details fold button
    if s.domains.len > 0 && ui.was_clicked(key(base, "crawl-fold-btn")) {
        s.crawl_details_open = !s.crawl_details_open;
        ui.request_animation_frame();
    }

    // Optional demo auto-type progression (stops permanently on any user edit)
    if s.auto_type.len > 0 && !s.auto_type_stopped {
        let elapsed_ms: f32 = max(0.0, ((kui_ui::now_secs() - s.started_at) as f32) * 1000.0);
        let total_chars = kui::utf8_char_count(s.auto_type);
        let step_chars = min(total_chars, (floor(elapsed_ms / 70.0) as i64));
        if step_chars < total_chars {
            var byte_end: i64 = 0;
            var count: i64 = 0;
            while count < step_chars && byte_end < s.auto_type.len {
                let _, nxt = kui_ui::utf8_next(s.auto_type, byte_end);
                byte_end = nxt;
                count += 1;
            }
            let partial = s.auto_type[0..byte_end];
            if s.domain_editor.value[..] != partial {
                s.domain_editor.set_text(partial);
            }
            if !reduced {
                ui.request_animation_frame();
            }
        } else {
            s.auto_type_stopped = true;
            let sample = buf128(s.auto_type);
            let _, added_ok = s.try_add_domain(sample, is_zh);
            if added_ok {
                s.domain_editor.set_text("");
            }
            ui.request_animation_frame();
        }
    }

    s.editor_focused = ui.is_focused(ed_id);
}

// --- Visual Primitives & Extracted Loop Helpers (Compiler-Safe) ---

fn card_btn_shadow(t: ObwTokens) -> kgpui::BoxShadow {
    kui_ui::box_shadow(
        kgpui::hsla(0.0, 0.0, 0.0, if t.dark { 0.30 } else { 0.05 }),
        kui_ui::point(0.0, 1.0),
        2.0,
        0.0,
    )
}

fn render_sk_bar(ui: kui_ui::Ui&, t: ObwTokens, w_px: f32, h_px: f32, rad: f32) -> kui_ui::El {
    kui_ui::div(ui).w(w_px).h(h_px).flex_none().rounded(rad).bg(t.sk)
}

fn render_agent_mark(
    ui: kui_ui::Ui&,
    seed: const u8[:],
    color: kgpui::Hsla,
    full: bool,
    busy: bool,
    elapsed_ms: f32,
    reduced: bool,
) -> kui_ui::El {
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
            row_el = row_el.child(
                kui_ui::div(ui).size(3.0).rounded(0.75).bg(color.opacity(alpha))
            );
        }
        grid = grid.child(row_el);
    }
    grid
}

fn render_monogram_tile(ui: kui_ui::Ui&, t: ObwTokens, text: const u8[:], side: f32, font_px: f32) -> kui_ui::El {
    let ch = monogram_char_buf(text);
    kui_ui::div(ui)
        .size(side)
        .flex_none()
        .rounded(4.0)
        .bg(t.dark_fill)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, ch).text_size(font_px).font_medium().text_color(t.on_dark))
}

fn render_step_dash(ui: kui_ui::Ui&, t: ObwTokens, active: bool) -> kui_ui::El {
    kui_ui::div(ui)
        .w(16.0)
        .h(3.0)
        .rounded(2.0)
        .bg(if active { t.dark_fill } else { t.line })
}

fn render_nav_group(
    ui: kui_ui::Ui&,
    t: ObwTokens,
    compact_side: bool,
    widths: const f32[:],
) -> kui_ui::El {
    var grp = kui_ui::div(ui)
        .px_pad(if compact_side { 0.0 } else { 4.0 })
        .flex_col()
        .gap(12.0);
    if compact_side {
        grp = grp.items_center();
    } else {
        grp = grp.child(render_sk_bar(ui, t, 30.0, 6.0, 3.0));
    }
    for i in 0..widths.len {
        var item = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(10.0)
            .child(render_sk_bar(ui, t, 10.0, 10.0, 3.0));
        if !compact_side {
            item = item.child(render_sk_bar(ui, t, widths[i], 8.0, 4.0));
        }
        grp = grp.child(item);
    }
    grp
}

fn render_preview_tab(
    ui: kui_ui::Ui&,
    t: ObwTokens,
    tab_id: u64,
    sk_w: f32,
    lbl: const u8[:],
    has_domains: bool,
    is_know: bool,
) -> kui_ui::El {
    let on = has_domains && is_know;
    var tab = kui_ui::div(ui)
        .id_u64(tab_id)
        .relative()
        .h(28.0)
        .pl(10.0)
        .pr(12.0)
        .rounded(7.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .whitespace_nowrap();
    if !on {
        tab = tab.border_1().border_color(t.line);
    }
    tab = tab.child(render_sk_bar(ui, t, 10.0, 10.0, 3.0));
    if has_domains {
        var txt = kui_ui::text_el(ui, lbl)
            .text_size(12.0)
            .text_color(if on { t.ink } else { t.muted });
        if on { txt = txt.font_medium(); }
        tab = tab.child(txt);
    } else {
        tab = tab.child(render_sk_bar(ui, t, sk_w, 8.0, 4.0));
    }
    tab
}

fn render_kpi_card(
    ui: kui_ui::Ui&,
    t: ObwTokens,
    idx: i64,
    w_lbl: f32,
    has_domains: bool,
    shown_sources: i64,
    pulse_alpha: f32,
) -> kui_ui::El {
    var card = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(82.0)
        .p(16.0)
        .rounded(10.0)
        .border_1()
        .border_color(t.line)
        .flex_col()
        .gap(14.0);
    if idx == 0 && has_domains {
        card = card
            .child(kui_ui::text_el(ui, kui::tr(ui, "Sources", "知识源")).text_size(12.0).text_color(t.muted))
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(kui_ui::div(ui).size(7.0).rounded_full().bg(t.green.opacity(pulse_alpha)))
                    .child(kui_ui::text_el(ui, str(shown_sources)).text_size(18.0).font_medium().text_color(t.ink))
            );
    } else {
        card = card
            .child(render_sk_bar(ui, t, w_lbl, 8.0, 4.0))
            .child(render_sk_bar(ui, t, 44.0, 16.0, 5.0));
    }
    card
}

fn render_chart_hairline(ui: kui_ui::Ui&, t: ObwTokens, top_px: f32) -> kui_ui::El {
    kui_ui::div(ui)
        .absolute()
        .left(0.0)
        .right(0.0)
        .top(top_px)
        .h(1.0)
        .bg(t.line)
}

fn render_chart_bar(ui: kui_ui::Ui&, t: ObwTokens, ratio: f32) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(ratio * 180.0)
        .rounded_tl(3.0)
        .rounded_tr(3.0)
        .rounded_bl(1.0)
        .rounded_br(1.0)
        .bg(t.sk)
}

fn render_knowledge_domain_row(
    ui: kui_ui::Ui&,
    t: ObwTokens,
    dom: const u8[:],
    row_idx: i64,
    is_last: bool,
    pulse_alpha: f32,
    is_zh: bool,
) -> kui_ui::El {
    let kind_lbl = infer_source_kind(ui, dom);
    let pages = domain_page_estimate(dom);
    let status_el = if is_zh {
        kui_ui::text_el(ui, str("实时同步 · ", pages, " 页")).text_size(11.0).font_medium().text_color(t.green_ink)
    } else {
        kui_ui::text_el(ui, str("Live · ", pages, " pages")).text_size(11.0).font_medium().text_color(t.green_ink)
    };
    let lead_icon = if row_idx == 0 {
        render_monogram_tile(ui, t, dom, 16.0, 9.5)
    } else {
        kui::pro_icon(ui, kui::ProIcon.Globe, 13.0, t.muted)
    };
    var row = kui_ui::div(ui).w_full().h(34.0).flex_row();
    if !is_last {
        row = row.border_b_1().border_color(t.line);
    }
    row
        .child(
            kui_ui::div(ui)
                .w(44.0)
                .flex_none()
                .border_r_1()
                .border_color(t.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::div(ui).size(7.0).rounded_full().bg(t.green.opacity(pulse_alpha)))
        )
        .child(
            kui_ui::div(ui)
                .w(210.0)
                .flex_none()
                .px_pad(12.0)
                .border_r_1()
                .border_color(t.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .overflow_hidden()
                .child(lead_icon)
                .child(
                    kui_ui::text_el(ui, dom)
                        .flex_1()
                        .min_w_0()
                        .text_size(12.5)
                        .font_medium()
                        .text_color(t.ink)
                        .truncate()
                )
        )
        .child(
            kui_ui::div(ui)
                .w(120.0)
                .flex_none()
                .px_pad(12.0)
                .border_r_1()
                .border_color(t.line)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .h(18.0)
                        .px_pad(6.0)
                        .rounded(5.0)
                        .bg(t.line)
                        .flex_row()
                        .items_center()
                        .whitespace_nowrap()
                        .child(kui_ui::text_el(ui, kind_lbl).text_size(11.0).font_medium().text_color(t.muted))
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .px_pad(12.0)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .h(18.0)
                        .px_pad(6.0)
                        .rounded(5.0)
                        .bg(t.green_soft)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .whitespace_nowrap()
                        .child(kui_ui::div(ui).size(5.0).rounded_full().bg(t.green_ink.opacity(pulse_alpha)))
                        .child(status_el)
                )
        )
}

fn render_knowledge_skeleton_row(
    ui: kui_ui::Ui&,
    t: ObwTokens,
    is_last: bool,
    has_domains: bool,
) -> kui_ui::El {
    var row = kui_ui::div(ui).w_full().h(34.0).flex_row();
    if !is_last {
        row = row.border_b_1().border_color(t.line);
    }
    if has_domains {
        row = row.opacity(0.45);
    }
    row
        .child(
            kui_ui::div(ui)
                .w(44.0)
                .flex_none()
                .border_r_1()
                .border_color(t.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(render_sk_bar(ui, t, 11.0, 8.0, 4.0))
        )
        .child(
            kui_ui::div(ui)
                .w(210.0)
                .flex_none()
                .px_pad(12.0)
                .border_r_1()
                .border_color(t.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(render_sk_bar(ui, t, 10.0, 10.0, 3.0))
                .child(render_sk_bar(ui, t, 104.0, 8.0, 4.0))
        )
        .child(
            kui_ui::div(ui)
                .w(120.0)
                .flex_none()
                .px_pad(12.0)
                .border_r_1()
                .border_color(t.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(render_sk_bar(ui, t, 10.0, 10.0, 3.0))
                .child(render_sk_bar(ui, t, 52.0, 8.0, 4.0))
        )
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .px_pad(12.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(render_sk_bar(ui, t, 10.0, 10.0, 3.0))
                .child(render_sk_bar(ui, t, 104.0, 8.0, 4.0))
        )
}

fn render_pair_card(ui: kui_ui::Ui&, t: ObwTokens) -> kui_ui::El {
    kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h(112.0)
        .p(16.0)
        .rounded(10.0)
        .border_1()
        .border_color(t.line)
        .flex_col()
        .gap(14.0)
        .child(render_sk_bar(ui, t, 88.0, 8.0, 4.0))
        .child(render_sk_bar(ui, t, 156.0, 8.0, 4.0))
}

fn render_domain_chip(
    ui: kui_ui::Ui&,
    base: u64,
    t: ObwTokens,
    dom: const u8[:],
    idx: i64,
) -> kui_ui::El {
    let is_primary = idx == 0;
    let rm_id = kui_ui::eid_index(key(base, "rm-dom"), idx);
    let rm_hov = ui.is_hovered(rm_id);
    var chip = kui_ui::div(ui)
        .h(26.0)
        .pl(if is_primary { 6.0 } else { 9.0 })
        .pr(4.0)
        .rounded(7.0)
        .bg(t.card)
        .border_1()
        .border_color(t.line)
        .shadow(card_btn_shadow(t))
        .flex_row()
        .items_center()
        .gap(6.0)
        .whitespace_nowrap();
    if is_primary {
        chip = chip.child(render_monogram_tile(ui, t, dom, 16.0, 9.5));
    }
    chip
        .child(kui_ui::text_el(ui, dom).text_size(13.0).font_medium().text_color(t.ink))
        .child(
            kui_ui::div(ui)
                .id_u64(rm_id)
                .role(kgpui::Role.Button)
                .aria_label(str(kui::tr(ui, "Remove", "移除"), " ", dom))
                .tab_index(0)
                .size(18.0)
                .ml(-2.0)
                .rounded(4.0)
                .hover_bg(t.line)
                .focus_ring(t.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, if rm_hov { t.ink } else { t.faint }))
        )
}

fn render_fact_row(ui: kui_ui::Ui&, t: ObwTokens, dom: const u8[:], is_zh: bool) -> kui_ui::El {
    let kind = infer_source_kind(ui, dom);
    let p_est = domain_page_estimate(dom);
    let p_el = if is_zh {
        kui_ui::text_el(ui, str(p_est, " 页")).text_size(12.0).text_color(t.faint)
    } else {
        kui_ui::text_el(ui, str(p_est, " pages")).text_size(12.0).text_color(t.faint)
    };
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
                .child(kui::pro_icon(ui, kui::ProIcon.Globe, 12.0, t.muted))
                .child(
                    kui_ui::text_el(ui, dom)
                        .flex_1()
                        .min_w_0()
                        .text_size(12.0)
                        .font_medium()
                        .text_color(t.ink)
                        .truncate()
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .whitespace_nowrap()
                .child(
                    kui_ui::div(ui)
                        .px_pad(5.0)
                        .py_pad(1.0)
                        .rounded(4.0)
                        .bg(t.line)
                        .child(kui_ui::text_el(ui, kind).text_size(11.0).text_color(t.muted))
                )
                .child(p_el)
        )
}

// --- Right-Hand Live Glided Dashboard Preview (1:1 parity with onboarding_website.rs:752-1815) ---

fn render_dashboard_preview(
    s: const OnboardingWebsiteScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    t: ObwTokens,
    container_w: f32,
    elapsed_s: f32,
    elapsed_ms: f32,
    reduced: bool,
    is_zh: bool,
) -> kui_ui::El {
    let has_domains = s.domains.len > 0;
    let compact_side = container_w <= 1180.0;
    let is_flat = s.layout == OnboardingWebsiteLayout.Flat;

    let domains_key = domains_key_hash(s);
    let primary_key: i64 = if has_domains { kui_ui::eid_hash(s.domains[0]) as i64 } else { 0 };
    let agent_key: i64 = if has_domains { 1 } else { 0 };

    let pulse_alpha: f32 = if reduced {
        1.0
    } else {
        ui.request_animation_frame();
        0.675 + 0.325 * cos((elapsed_ms / 1600.0) * 6.2831853)
    };

    // Smooth vertical glide so Knowledge table sits squarely in the viewport (-548 -> -620 - len*6)
    let base_target_y: f32 = -620.0 - min(s.domains.len, 4) * 6.0;
    let spring_y = kui::pro_spring_f32(ui, key(base, "preview-y-sp"), base_target_y, 0.34);
    let glide_y: f32 = if reduced {
        base_target_y
    } else {
        let intro_t = kui_ui::clamp01(elapsed_s / 0.95);
        if intro_t < 1.0 {
            ui.request_animation_frame();
        }
        let intro = kui::pro_ease(intro_t);
        -548.0 + (spring_y - (-548.0)) * intro
    };

    let kpi_sources = max(0.0, kui::pro_spring_f32(ui, key(base, "kpi-sources-sp"), s.domains.len * 1.0, 0.24));
    let shown_sources = max(1, round(kpi_sources) as i64);

    let scan_ratio: f32 = if !has_domains {
        0.0
    } else if s.last_domain_anim >= 0.0 {
        let dt = kui_ui::clamp01(((kui_ui::now_secs() - s.last_domain_anim) as f32) / 0.70);
        if !reduced && dt < 1.0 {
            ui.request_animation_frame();
            0.45 + 0.55 * kui::pro_ease(dt)
        } else {
            1.0
        }
    } else {
        1.0
    };

    // Decorative sidebar (232px / 52px compact, 7 nav groups)
    var ws_header = kui_ui::div(ui)
        .w_full()
        .h(32.0)
        .px_pad(if compact_side { 0.0 } else { 8.0 })
        .rounded(8.0)
        .flex_row()
        .items_center()
        .gap(8.0);
    if compact_side { ws_header = ws_header.justify_center(); }
    if has_domains {
        let brand = derive_brand_title(s.domains[0]);
        ws_header = ws_header.child(render_monogram_tile(ui, t, brand, 18.0, 10.5));
        if !compact_side {
            ws_header = ws_header
                .child(kui_ui::text_el(ui, brand).text_size(13.0).font_medium().text_color(t.ink).truncate())
                .child(kui_ui::div(ui).size(4.0).flex_none().rounded_full().bg(t.faint.opacity(0.6)));
        }
    } else {
        ws_header = ws_header.child(render_sk_bar(ui, t, 16.0, 16.0, 4.0));
        if !compact_side {
            ws_header = ws_header
                .child(render_sk_bar(ui, t, 64.0, 8.0, 4.0))
                .child(kui_ui::div(ui).size(4.0).flex_none().rounded_full().bg(t.faint.opacity(0.6)));
        }
    }

    let g0: f32[2] = [76.0, 68.0];
    let g1: f32[2] = [60.0, 76.0];
    let g2: f32[2] = [80.0, 72.0];
    let g3: f32[2] = [56.0, 64.0];
    let g4: f32[3] = [84.0, 70.0, 60.0];
    let g5: f32[2] = [72.0, 64.0];
    let g6: f32[3] = [80.0, 56.0, 68.0];

    var side_col = kui_ui::div(ui)
        .id_u64(key(base, "preview-side"))
        .w(if compact_side { 52.0 } else { 232.0 })
        .flex_none()
        .px_pad(if compact_side { 8.0 } else { 12.0 })
        .py_pad(10.0)
        .flex_col()
        .gap(22.0);
    if is_flat {
        side_col = side_col.bg(t.side).border_r_1().border_color(t.line);
    }
    side_col = side_col
        .child(kui::pro_view_transition(ui, key(base, "ws-head-tx"), primary_key, ws_header))
        .child(render_nav_group(ui, t, compact_side, g0))
        .child(render_nav_group(ui, t, compact_side, g1))
        .child(render_nav_group(ui, t, compact_side, g2))
        .child(render_nav_group(ui, t, compact_side, g3))
        .child(render_nav_group(ui, t, compact_side, g4))
        .child(render_nav_group(ui, t, compact_side, g5))
        .child(render_nav_group(ui, t, compact_side, g6));

    // Body top bar (48px, 28px icon buttons)
    let body_bar = kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .flex_none()
        .px_pad(16.0)
        .border_b_1()
        .border_color(t.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(kui::pro_icon(ui, kui::ProIcon.SidebarLeft, 15.0, t.faint))
                .child(if has_domains {
                    kui_ui::text_el(ui, kui::tr(ui, "Knowledge", "知识库")).text_size(13.0).font_medium().text_color(t.muted)
                } else {
                    render_sk_bar(ui, t, 88.0, 8.0, 4.0)
                })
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
                        .bg(t.side)
                        .border_1()
                        .border_color(t.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Thread, 14.0, t.faint))
                )
                .child(
                    kui_ui::div(ui)
                        .size(28.0)
                        .rounded(6.0)
                        .bg(t.side)
                        .border_1()
                        .border_color(t.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_svg(ui, HELP_CIRCLE_SVG, 14.0, 24.0, t.faint))
                )
        );

    // Tabs row (28px height + pro_pill_indicator)
    let tabs_surf_id = key(base, "preview-tabs-surf");
    let tab0_id = key(base, "preview-tab-0");
    let tab1_id = key(base, "preview-tab-1");
    let tab2_id = key(base, "preview-tab-2");
    let tab3_id = key(base, "preview-tab-3");
    var tabs_row = kui_ui::div(ui)
        .id_u64(tabs_surf_id)
        .relative()
        .w_full()
        .px_pad(16.0)
        .py_pad(10.0)
        .border_b_1()
        .border_color(t.line)
        .flex_row()
        .items_center()
        .gap(8.0)
        .overflow_hidden();
    if has_domains {
        tabs_row = tabs_row.child(kui::pro_pill_indicator(ui, tabs_surf_id, tab2_id, 7.0, t.side, t.line_firm, false));
    }
    tabs_row = tabs_row
        .child(render_preview_tab(ui, t, tab0_id, 96.0, kui::tr(ui, "Overview", "概览"), has_domains, false))
        .child(render_preview_tab(ui, t, tab1_id, 72.0, kui::tr(ui, "Threads", "会话"), has_domains, false))
        .child(render_preview_tab(ui, t, tab2_id, 110.0, kui::tr(ui, "Knowledge", "知识库"), has_domains, true))
        .child(render_preview_tab(ui, t, tab3_id, 88.0, kui::tr(ui, "Analytics", "分析"), has_domains, false));

    // Section 1: 3 KPI cards (live Sources count on card 0)
    let kpi_ws: f32[3] = [64.0, 52.0, 72.0];
    var kpis_row = kui_ui::div(ui).w_full().flex_row().gap(12.0);
    for ki in 0..3 {
        kpis_row = kpis_row.child(render_kpi_card(ui, t, ki, kpi_ws[ki], has_domains, shown_sources, pulse_alpha));
    }

    // Section 2: Agent Indexing / Draft card (pixel wave + pro_spring_bar_keyed)
    let agent_section = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(8.0)
                .child(render_sk_bar(ui, t, 68.0, 11.0, 4.0))
                .child(render_sk_bar(ui, t, 246.0, 8.0, 4.0))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(168.0)
                .p(16.0)
                .rounded(10.0)
                .border_1()
                .border_color(t.line)
                .flex_col()
                .gap(14.0)
                .child(
                    kui_ui::div(ui)
                        .h(28.0)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(render_agent_mark(ui, "lumen-assistant", t.blue, false, has_domains, elapsed_ms, reduced))
                        .child(render_sk_bar(ui, t, 120.0, 8.0, 4.0))
                        .child(
                            kui_ui::div(ui)
                                .h(18.0)
                                .px_pad(6.0)
                                .rounded(5.0)
                                .bg(if has_domains { t.green_soft } else { t.line })
                                .flex_row()
                                .items_center()
                                .whitespace_nowrap()
                                .child(
                                    kui_ui::text_el(
                                        ui,
                                        if has_domains { kui::tr(ui, "Indexing", "索引中") } else { kui::tr(ui, "Draft", "草稿") },
                                    )
                                        .text_size(11.0)
                                        .font_medium()
                                        .text_color(if has_domains { t.green_ink } else { t.muted })
                                )
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .min_h(52.0)
                        .px_pad(14.0)
                        .py_pad(10.0)
                        .rounded_tl(4.0)
                        .rounded_tr(12.0)
                        .rounded_bl(12.0)
                        .rounded_br(12.0)
                        .bg(t.side)
                        .border_1()
                        .border_color(t.line)
                        .flex_col()
                        .justify_center()
                        .gap(8.0)
                        .child(render_sk_bar(ui, t, 280.0, 8.0, 4.0))
                        .child(if has_domains {
                            kui_ui::div(ui)
                                .w(210.0)
                                .child(kui::pro_spring_bar_keyed(ui, key(base, "agent-idx-bar"), scan_ratio, t.green, t.line, 4.0, 999.0))
                        } else {
                            render_sk_bar(ui, t, 190.0, 8.0, 4.0)
                        })
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .child(render_sk_bar(ui, t, 88.0, 8.0, 4.0))
                        .child(render_sk_bar(ui, t, 56.0, 16.0, 5.0))
                )
        );

    // Section 3: 28-bar Conversations chart (36px header, 210px plot, 5 y-ticks, 4 hairlines)
    var y_ticks = kui_ui::div(ui).h_full().pb(4.0).flex_col().justify_between();
    for _ in 0..5 {
        y_ticks = y_ticks.child(render_sk_bar(ui, t, 24.0, 8.0, 4.0));
    }
    let hairlines: f32[4] = [0.0, 0.25, 0.50, 0.75];
    var bars_area = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .h_full()
        .relative()
        .pb(4.0)
        .flex_row()
        .items_end()
        .gap(6.0);
    for hi in 0..4 {
        bars_area = bars_area.child(render_chart_hairline(ui, t, hairlines[hi] * 184.0));
    }
    for bi in 0..28 {
        bars_area = bars_area.child(render_chart_bar(ui, t, CHART_BARS[bi]));
    }

    let chart_section = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(8.0)
                .child(render_sk_bar(ui, t, 68.0, 11.0, 4.0))
                .child(render_sk_bar(ui, t, 246.0, 8.0, 4.0))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .rounded(10.0)
                .border_1()
                .border_color(t.line)
                .overflow_hidden()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(36.0)
                        .px_pad(14.0)
                        .border_b_1()
                        .border_color(t.line)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(render_sk_bar(ui, t, 10.0, 10.0, 3.0))
                        .child(render_sk_bar(ui, t, 88.0, 8.0, 4.0))
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(210.0)
                        .px_pad(14.0)
                        .pt(14.0)
                        .pb(12.0)
                        .flex_row()
                        .gap(14.0)
                        .child(y_ticks)
                        .child(bars_area)
                )
        );

    // Section 4: Knowledge table — CENTER STAGE (min 6 rows, 36px head / 34px rows, cols 44/210/120/flex)
    let know_head = if has_domains {
        kui_ui::div(ui)
            .min_h(28.0)
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Knowledge", "知识库"))
                    .text_size(14.0)
                    .line_height(16.0)
                    .font_medium()
                    .text_color(t.ink)
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Pages and help centers your assistant learns from",
                        "助手回答问题时实时检索的网站与文档来源",
                    ),
                )
                    .text_size(12.0)
                    .line_height(16.0)
                    .text_color(t.muted)
            )
    } else {
        kui_ui::div(ui)
            .min_h(28.0)
            .flex_col()
            .gap(8.0)
            .child(render_sk_bar(ui, t, 68.0, 11.0, 4.0))
            .child(render_sk_bar(ui, t, 246.0, 8.0, 4.0))
    };

    let row_slots = max(s.domains.len, 6);
    var know_table = kui_ui::div(ui)
        .w_full()
        .rounded(10.0)
        .border_1()
        .border_color(t.line)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .w_full()
                .h(36.0)
                .bg(t.side)
                .border_b_1()
                .border_color(t.line)
                .flex_row()
                .child(
                    kui_ui::div(ui)
                        .w(44.0)
                        .flex_none()
                        .border_r_1()
                        .border_color(t.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_sk_bar(ui, t, 11.0, 8.0, 4.0))
                )
                .child(
                    kui_ui::div(ui)
                        .w(210.0)
                        .flex_none()
                        .px_pad(12.0)
                        .border_r_1()
                        .border_color(t.line)
                        .flex_row()
                        .items_center()
                        .child(if has_domains {
                            kui_ui::text_el(ui, kui::tr(ui, "Source", "域名来源"))
                                .text_size(11.5)
                                .font_medium()
                                .text_color(t.muted)
                        } else {
                            render_sk_bar(ui, t, 56.0, 8.0, 4.0)
                        })
                )
                .child(
                    kui_ui::div(ui)
                        .w(120.0)
                        .flex_none()
                        .px_pad(12.0)
                        .border_r_1()
                        .border_color(t.line)
                        .flex_row()
                        .items_center()
                        .child(if has_domains {
                            kui_ui::text_el(ui, kui::tr(ui, "Type", "类型"))
                                .text_size(11.5)
                                .font_medium()
                                .text_color(t.muted)
                        } else {
                            render_sk_bar(ui, t, 40.0, 8.0, 4.0)
                        })
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .px_pad(12.0)
                        .flex_row()
                        .items_center()
                        .child(if has_domains {
                            kui_ui::text_el(ui, kui::tr(ui, "Status", "状态"))
                                .text_size(11.5)
                                .font_medium()
                                .text_color(t.muted)
                        } else {
                            render_sk_bar(ui, t, 72.0, 8.0, 4.0)
                        })
                )
        );

    for row_idx in 0..row_slots {
        let is_last = row_idx + 1 == row_slots;
        if row_idx < s.domains.len {
            know_table = know_table.child(
                render_knowledge_domain_row(ui, t, s.domains[row_idx], row_idx, is_last, pulse_alpha, is_zh)
            );
        } else {
            know_table = know_table.child(render_knowledge_skeleton_row(ui, t, is_last, has_domains));
        }
    }

    let know_section = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(14.0)
        .child(know_head)
        .child(know_table);

    // Section 5: Live Q&A preview card right below the Knowledge table
    let asst_name_el = if has_domains {
        let brand = derive_brand_title(s.domains[0]);
        kui_ui::text_el(ui, str(brand, " Assistant"))
            .text_size(12.0)
            .line_height(16.0)
            .font_medium()
            .text_color(t.muted)
    } else {
        kui_ui::text_el(ui, kui::tr(ui, "Assistant", "智能助手"))
            .text_size(12.0)
            .line_height(16.0)
            .font_medium()
            .text_color(t.muted)
    };

    var qa_foot = kui_ui::div(ui)
        .h(20.0)
        .pl(26.0)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(ui, "It answers everything itself", "所有问题均由助手独立解答"),
            )
                .text_size(12.0)
                .text_color(t.muted)
        );
    if has_domains {
        qa_foot = qa_foot.child(
            kui_ui::div(ui)
                .h(18.0)
                .px_pad(6.0)
                .rounded(5.0)
                .bg(t.blue.opacity(0.12))
                .flex_row()
                .items_center()
                .whitespace_nowrap()
                .child(
                    kui_ui::text_el(ui, str(s.domains[0], "/pricing"))
                        .text_size(11.0)
                        .font_medium()
                        .text_color(t.blue)
                )
        );
    }

    let chat_section = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(8.0)
                .child(render_sk_bar(ui, t, 68.0, 11.0, 4.0))
                .child(render_sk_bar(ui, t, 246.0, 8.0, 4.0))
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .p(16.0)
                .rounded(10.0)
                .border_1()
                .border_color(t.line)
                .flex_col()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_start()
                        .gap(10.0)
                        .child(
                            kui_ui::div(ui)
                                .mt(10.0)
                                .child(render_agent_mark(ui, "customer", t.ink, true, false, elapsed_ms, reduced))
                        )
                        .child(
                            kui_ui::div(ui)
                                .px_pad(14.0)
                                .py_pad(9.0)
                                .rounded_tl(4.0)
                                .rounded_tr(12.0)
                                .rounded_bl(12.0)
                                .rounded_br(12.0)
                                .bg(t.card)
                                .border_1()
                                .border_color(t.line)
                                .child(
                                    kui_ui::text_el(
                                        ui,
                                        kui::tr(ui, "Can I change my plan mid-month?", "月中可以随时更换套餐吗？"),
                                    )
                                        .text_size(13.0)
                                        .text_color(t.ink)
                                )
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .max_w(400.0)
                        .flex_row()
                        .items_start()
                        .gap(10.0)
                        .child(
                            kui_ui::div(ui)
                                .mt(28.0)
                                .child(render_agent_mark(ui, "lumen-assistant", t.blue, false, false, elapsed_ms, reduced))
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .flex_col()
                                .gap(4.0)
                                .child(kui_ui::div(ui).pl(2.0).child(asst_name_el))
                                .child(
                                    kui_ui::div(ui)
                                        .w_full()
                                        .px_pad(14.0)
                                        .py_pad(10.0)
                                        .rounded_tl(4.0)
                                        .rounded_tr(12.0)
                                        .rounded_bl(12.0)
                                        .rounded_br(12.0)
                                        .bg(t.side)
                                        .border_1()
                                        .border_color(t.line)
                                        .child(
                                            kui_ui::text_el(
                                                ui,
                                                kui::tr(
                                                    ui,
                                                    "Yes. You can change your plan at any time; the difference is prorated.",
                                                    "可以的，您可以随时变更套餐，剩余周期差价会自动按天数折算。",
                                                ),
                                            )
                                                .text_size(13.0)
                                                .line_height(19.0)
                                                .text_color(t.ink)
                                        )
                                )
                        )
                )
                .child(qa_foot)
        );

    // Section 6: Bottom pair of cards
    var pair_section = kui_ui::div(ui).w_full().flex_row().gap(12.0);
    for _ in 0..2 {
        pair_section = pair_section.child(render_pair_card(ui, t));
    }

    var body_col = kui_ui::div(ui)
        .id_u64(key(base, "preview-body"))
        .flex_1()
        .min_w_0()
        .flex_col();
    if !is_flat {
        body_col = body_col
            .mt(8.0)
            .mb(8.0)
            .rounded_tl(10.0)
            .rounded_bl(10.0)
            .bg(t.card)
            .border_1()
            .border_color(t.line);
    }
    body_col = body_col
        .child(body_bar)
        .child(tabs_row)
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(16.0)
                .pt(20.0)
                .pb(40.0)
                .flex_col()
                .gap(28.0)
                .child(kpis_row)
                .child(kui::pro_view_transition(ui, key(base, "agent-sec-tx"), agent_key, agent_section))
                .child(chart_section)
                .child(kui::pro_view_transition(ui, key(base, "know-sec-tx"), domains_key, know_section))
                .child(kui::pro_view_transition(ui, key(base, "qa-sec-tx"), primary_key, chat_section))
                .child(pair_section)
        );

    let win = kui_ui::div(ui)
        .id_u64(key(base, "preview-win"))
        .mt(glide_y)
        .w_full()
        .rounded_tl(12.0)
        .bg(if is_flat { t.card } else { t.page })
        .border_t_1()
        .border_l_1()
        .border_color(t.line)
        .overflow_hidden()
        .flex_row()
        .child(side_col)
        .child(body_col);

    let split_ratio: f32 = if container_w < 1040.0 { 0.48 } else { 0.50 };
    kui_ui::div(ui)
        .id_u64(key(base, "preview-layer"))
        .absolute()
        .top(56.0)
        .bottom(0.0)
        .left(round(container_w * split_ratio))
        .right(0.0)
        .pt(24.0)
        .pl(8.0)
        .overflow_hidden()
        .child(win)
        // Top 36px & bottom 96px vertical fade masks
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(0.0)
                .left(0.0)
                .right(0.0)
                .h(36.0)
                .bg_gradient(t.bg, t.bg.opacity(0.0), 1.5707963)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .bottom(0.0)
                .left(0.0)
                .right(0.0)
                .h(96.0)
                .bg_gradient(t.bg.opacity(0.0), t.bg, 1.5707963)
        )
}

// --- Loading Skeleton (1:1 parity with onboarding_website.rs:1817-1866) ---

fn render_loading_skeleton(
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    split_ratio: f32,
    left_pad: f32,
    container_w: f32,
    elapsed_s: f32,
    reduced: bool,
) -> kui_ui::El {
    let phase: f32 = if reduced {
        0.25
    } else {
        ui.request_animation_frame();
        let cyc = elapsed_s / 1.4;
        cyc - floor(cyc)
    };
    let bar_w: f32 = min(420.0, max(180.0, if narrow { container_w - 40.0 } else { container_w * split_ratio - left_pad * 2.0 }));

    var col = kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .flex_1()
        .min_h_0()
        .py_pad(24.0)
        .flex_col()
        .items_center()
        .justify_center();
    if narrow {
        col = col.w_full().px_pad(20.0);
    } else {
        col = col.w_pct(split_ratio).px_pad(left_pad);
    }
    col.child(
        kui_ui::div(ui)
            .w_full()
            .max_w(440.0)
            .flex_col()
            .items_center()
            .gap(12.0)
            .child(kui::pro_skeleton_bar_shimmer(ui, 76.0, 4.0, 2.0, phase))
            .child(kui_ui::div(ui).mt(6.0).child(kui::pro_skeleton_bar_shimmer(ui, min(296.0, bar_w), 26.0, 6.0, phase + 0.06)))
            .child(kui::pro_skeleton_bar_shimmer(ui, min(336.0, bar_w), 14.0, 4.0, phase + 0.12))
            .child(kui_ui::div(ui).w_full().mt(16.0).flex_row().justify_center().child(kui::pro_skeleton_bar_shimmer(ui, bar_w, 44.0, 12.0, phase + 0.18)))
    )
}

// --- Top-Level Screen Render ---

fn render(s: OnboardingWebsiteScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let t = obw_tokens(ui.dark_mode || kui::theme_global().mode == kui::ThemeMode.Dark);
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    let base = kui_ui::eid_hash(s.id_str);

    // 1. Process all interactions BEFORE building chips, crawl card, and right dashboard preview.
    s.update_interactions(ui, base, reduced);

    let elapsed_s: f32 = max(0.0, (kui_ui::now_secs() - s.started_at) as f32);
    let elapsed_ms: f32 = elapsed_s * 1000.0;

    let measured_w = ui.bounds_of(base).size.width;
    let container_w: f32 = if measured_w > 10.0 { measured_w } else { ui.viewport_w };
    let narrow = container_w < 740.0;
    let split_ratio: f32 = if container_w < 1040.0 { 0.48 } else { 0.50 };
    let left_pad: f32 = if container_w < 980.0 { 24.0 } else { 40.0 };

    // 2. Top 56px bar
    let logout_id = key(base, "logout-btn");
    let logout_hov = ui.is_hovered(logout_id);
    let back_id = key(base, "top-back");
    let back_hov = ui.is_hovered(back_id);

    var top_left = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .whitespace_nowrap()
                .child(kui::pro_svg(ui, LUMEN_MARK_SVG, 20.0, 24.0, t.dark_fill))
                .child(kui_ui::text_el(ui, s.product).text_size(14.0).font_medium().text_color(t.ink))
        );
    if s.show_back {
        top_left = top_left.child(
            kui_ui::div(ui)
                .id_u64(back_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Back", "返回"))
                .tab_index(0)
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .rounded(6.0)
                .bg(t.card)
                .border_1()
                .border_color(if back_hov { t.line_firm } else { t.line })
                .focus_ring(t.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .gap(5.0)
                .whitespace_nowrap()
                .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 14.0, t.faint))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Back", "返回")).text_size(13.0).font_medium().text_color(t.ink))
        );
    }

    var top_right = kui_ui::div(ui).flex_row().items_center().gap(12.0);
    if !narrow {
        top_right = top_right.child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(4.0)
                .whitespace_nowrap()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Logged in as", "当前登录"))
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(t.faint)
                )
                .child(
                    kui_ui::text_el(ui, s.email)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(t.muted)
                )
        );
    }
    top_right = top_right.child(
        kui_ui::div(ui)
            .id_u64(logout_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Log out", "退出登录"))
            .tab_index(0)
            .h(28.0)
            .pl(8.0)
            .pr(10.0)
            .rounded(6.0)
            .bg(t.card)
            .border_1()
            .border_color(if logout_hov { t.line_firm } else { t.line })
            .shadow(card_btn_shadow(t))
            .focus_ring(t.focus)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(6.0)
            .whitespace_nowrap()
            .child(kui::pro_svg(ui, LOGOUT_SVG, 14.0, 24.0, t.faint))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Log out", "退出登录")).text_size(13.0).font_medium().text_color(t.ink))
    );

    let top_bar = kui_ui::div(ui)
        .id_u64(key(base, "top-bar"))
        .w_full()
        .h(56.0)
        .flex_none()
        .px_pad(if narrow { 16.0 } else { 24.0 })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(top_left)
        .child(top_right);

    // 3. Bottom 48px footer
    let terms_id = key(base, "foot-terms");
    let priv_id = key(base, "foot-privacy");
    let terms_hov = ui.is_hovered(terms_id);
    let priv_hov = ui.is_hovered(priv_id);

    let footer = kui_ui::div(ui)
        .id_u64(key(base, "footer"))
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
                .text_color(t.faint)
        )
        .child(
            kui_ui::div(ui)
                .id_u64(terms_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Terms", "服务条款"))
                .tab_index(0)
                .rounded(4.0)
                .focus_ring(t.focus)
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Terms", "服务条款"))
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(if terms_hov { t.muted } else { t.faint })
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(priv_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Privacy", "隐私政策"))
                .tab_index(0)
                .rounded(4.0)
                .focus_ring(t.focus)
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Privacy", "隐私政策"))
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(if priv_hov { t.muted } else { t.faint })
                )
        );

    // 4. Left-column step body (loading | empty | main wizard)
    let left_main = if s.loading {
        render_loading_skeleton(ui, base, narrow, split_ratio, left_pad, container_w, elapsed_s, reduced)
    } else if s.empty {
        let empty_btn_id = key(base, "empty-start");
        let empty_btn_hov = ui.is_hovered(empty_btn_id);
        let empty_card = kui::pro_empty_state(
            ui,
            kui::ProIcon.Globe,
            kui::tr(ui, "No knowledge domains yet", "尚未添加网站域名"),
            kui::tr(
                ui,
                "Add your company website, docs, or help center so your assistant can ground every answer.",
                "添加公司官网、文档站或帮助中心域名，以便智能助手据此回答问题。",
            ),
        ).child(
            kui_ui::div(ui)
                .id_u64(empty_btn_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Add website", "添加网站"))
                .tab_index(0)
                .mt(4.0)
                .h(32.0)
                .px_pad(12.0)
                .rounded(7.0)
                .bg(t.dark_fill)
                .opacity(if empty_btn_hov { 0.88 } else { 1.0 })
                .focus_ring(t.focus)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Add website", "添加网站"))
                        .text_size(13.0)
                        .font_medium()
                        .text_color(t.on_dark)
                )
        );

        var empty_col = kui_ui::div(ui)
            .id_u64(key(base, "empty-col"))
            .flex_1()
            .min_h_0()
            .py_pad(24.0)
            .flex_col()
            .items_center()
            .justify_center();
        if narrow {
            empty_col = empty_col.w_full().px_pad(20.0);
        } else {
            empty_col = empty_col.w_pct(split_ratio).px_pad(left_pad);
        }
        empty_col.child(kui_ui::div(ui).w_full().max_w(440.0).child(empty_card))
    } else {
        let draft_trimmed = trim_ws(s.domain_editor.value);
        let draft_norm = normalize_domain(draft_trimmed);
        let has_doms = s.domains.len > 0;
        let has_error = s.invalid_error.len > 0;
        let can_add = draft_trimmed.len > 0;
        let can_go = has_doms || is_valid_domain(draft_norm);

        let focus_t = kui_ui::clamp01(
            kui::pro_spring_f32(ui, key(base, "url-focus-sp"), if s.editor_focused { 1.0 } else { 0.0 }, 0.18)
        );
        let add_alpha = kui_ui::clampf(
            kui::pro_spring_f32(ui, key(base, "add-btn-sp"), if can_add { 1.0 } else { 0.45 }, 0.18),
            0.45,
            1.0,
        );
        let go_alpha = kui_ui::clampf(
            kui::pro_spring_f32(ui, key(base, "go-btn-sp"), if can_go { 1.0 } else { 0.45 }, 0.18),
            0.45,
            1.0,
        );

        var total_pages: i64 = 0;
        for pi in 0..s.domains.len {
            total_pages += domain_page_estimate(s.domains[pi]);
        }
        let anim_pages = max(0.0, kui::pro_spring_f32(ui, key(base, "left-pages-sp"), total_pages * 1.0, 0.28));

        let left_scan_ratio: f32 = if !has_doms {
            0.0
        } else if s.last_domain_anim >= 0.0 {
            let dt = kui_ui::clamp01(((kui_ui::now_secs() - s.last_domain_anim) as f32) / 0.70);
            if !reduced && dt < 1.0 {
                ui.request_animation_frame();
                0.42 + 0.58 * kui::pro_ease(dt)
            } else {
                1.0
            }
        } else {
            1.0
        };

        // Drift phase for the ambient 3-lobe radial aura
        let drift_dx: f32 = if reduced {
            0.0
        } else {
            ui.request_animation_frame();
            sin((elapsed_s / 9.0) * 3.14159265) * 8.0
        };
        let glow_alpha: f32 = (if t.dark { 0.22 } else { 0.28 }) * (1.0 + 0.30 * focus_t);

        // Step dashes
        var step_dashes = kui_ui::div(ui).mb(20.0).flex_row().items_center().gap(4.0);
        for si in 1..(s.steps + 1) {
            step_dashes = step_dashes.child(render_step_dash(ui, t, si <= s.step));
        }

        // Dynamic email-derived placeholder + persistent Editor via `kui::input_line`
        let ph = s.placeholder_domain();
        let editor_el = kui::input_line(
            ui,
            s.domain_editor,
            ph,
            13.0,
            42.0,
            if has_error { t.red } else { t.ink },
            t.faint,
            t.blue.opacity(0.22),
        ).aria_label(kui::tr(ui, "Website or docs domain", "网站或文档域名"));

        // `+` Add button
        let add_btn_id = key(base, "add-domain");
        let add_hov = ui.is_hovered(add_btn_id);
        var add_btn = kui_ui::div(ui)
            .id_u64(add_btn_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Add domain", "添加域名"))
            .tab_index(0)
            .size(28.0)
            .flex_none()
            .rounded(8.0)
            .bg(t.card)
            .border_1()
            .border_color(if can_add && add_hov { t.line_firm } else { t.line })
            .shadow(card_btn_shadow(t))
            .opacity(add_alpha)
            .focus_ring(t.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Plus, 14.0, t.ink));
        if can_add { add_btn = add_btn.cursor_pointer(); }

        // `->` Continue button
        let go_btn_id = key(base, "continue-btn");
        let go_hov = ui.is_hovered(go_btn_id);
        var go_btn = kui_ui::div(ui)
            .id_u64(go_btn_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Continue", "继续"))
            .tab_index(0)
            .size(28.0)
            .flex_none()
            .rounded(8.0)
            .bg(t.dark_fill)
            .opacity(if can_go && go_hov { min(go_alpha, 0.88) } else { go_alpha })
            .focus_ring(t.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 14.0, t.on_dark));
        if can_go { go_btn = go_btn.cursor_pointer(); }

        let box_border_c = if has_error {
            t.red.opacity(0.65)
        } else {
            kui::pro_mix_color(t.line, t.line_firm, focus_t)
        };
        let box_shadow = kui_ui::box_shadow(
            kgpui::hsla(0.0, 0.0, 0.0, if t.dark { 0.30 + 0.12 * focus_t } else { 0.05 + 0.03 * focus_t }),
            kui_ui::point(0.0, 1.0 + focus_t),
            2.0 + 4.0 * focus_t,
            0.0,
        );

        // Responsive 3-lobe ambient aura (blue -> purple -> pink) behind 44px input pill
        let input_wrap = kui_ui::div(ui)
            .id_u64(key(base, "input-wrap"))
            .relative()
            .w_full()
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(8.0 + drift_dx)
                    .top(6.0)
                    .w_pct(0.36)
                    .h(32.0)
                    .rounded_full()
                    .shadow(kui_ui::box_shadow(t.blue.opacity(glow_alpha), kui_ui::point(0.0, 4.0), 28.0, 6.0))
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .top(4.0)
                    .left(0.0)
                    .right(0.0)
                    .flex_row()
                    .justify_center()
                    .child(
                        kui_ui::div(ui)
                            .w_pct(0.36)
                            .h(36.0)
                            .rounded_full()
                            .shadow(kui_ui::box_shadow(t.purple.opacity(glow_alpha), kui_ui::point(drift_dx * 0.5, 2.0), 28.0, 6.0))
                    )
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .right(8.0 - drift_dx)
                    .top(6.0)
                    .w_pct(0.34)
                    .h(32.0)
                    .rounded_full()
                    .shadow(kui_ui::box_shadow(t.pink.opacity(glow_alpha), kui_ui::point(0.0, 2.0), 28.0, 6.0))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "input-box"))
                    .relative()
                    .w_full()
                    .h(44.0)
                    .pl(14.0)
                    .pr(8.0)
                    .rounded(12.0)
                    .bg(t.card)
                    .border_1()
                    .border_color(box_border_c)
                    .shadow(box_shadow)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(editor_el)
                    .child(add_btn)
                    .child(go_btn)
            );

        // Domain chips row (strictly added domains only — zero invented suggestion pills!)
        var chips_row = kui_ui::div(ui)
            .id_u64(key(base, "chips-row"))
            .w_full()
            .mt(10.0)
            .min_h(26.0)
            .flex_row()
            .flex_wrap()
            .justify_center()
            .gap(6.0);
        for ci in 0..s.domains.len {
            chips_row = chips_row.child(render_domain_chip(ui, base, t, s.domains[ci], ci));
        }

        // Validation error fold (`pro_phase` + `pro_fold`)
        let err_amt = kui::pro_phase(ui, key(base, "url-err-phase"), has_error, 0.20, 0.16);
        let err_fold = if err_amt > 0.002 {
            let show_kind = if has_error { s.invalid_kind } else { s.last_invalid_kind };
            let err_txt: const u8[:] = if show_kind == 1 {
                kui::tr(
                    ui,
                    "Enter a valid domain like northwind.com or docs.northwind.com",
                    "请输入有效域名，例如 northwind.com 或 docs.northwind.com",
                )
            } else if show_kind == 2 {
                kui::tr(
                    ui,
                    "Add your company website domain to continue.",
                    "请先添加至少一个公司网站域名后再继续。",
                )
            } else if has_error {
                s.invalid_error
            } else {
                s.last_invalid_error
            };
            let err_content = kui_ui::div(ui)
                .w_full()
                .pt(8.0)
                .flex_row()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, err_txt)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(t.red)
                        .text_center()
                );
            kui::pro_fold(ui, key(base, "url-err-fold"), err_amt, 24.0, err_content)
        } else {
            kui_ui::div(ui)
        };

        // Crawl progress card (`pro_phase` presence + `pro_spring_bar_keyed` + `pro_fold` + `pro_view_transition`)
        let crawl_amt = kui::pro_phase(ui, key(base, "crawl-card-pres"), has_doms, 0.22, 0.16);
        let crawl_presence = if crawl_amt > 0.002 {
            let dom_count = s.domains.len;
            let pages_rounded = round(anim_pages) as i64;
            let crawl_summary_lbl = if is_zh {
                buf128(str("已扫描 ", dom_count, " 个来源 · 发现约 ", pages_rounded, " 个页面"))
            } else {
                buf128(str(
                    "Scanned ",
                    dom_count,
                    if dom_count == 1 { " source" } else { " sources" },
                    " · ~",
                    pages_rounded,
                    " pages discovered",
                ))
            };

            let facts_amt = kui::pro_phase(ui, key(base, "extracted-facts-phase"), has_doms && s.crawl_details_open, 0.20, 0.16);
            let facts_fold = if facts_amt > 0.002 {
                var facts_rows = kui_ui::div(ui)
                    .w_full()
                    .pt(8.0)
                    .mt(8.0)
                    .border_t_1()
                    .border_color(t.line)
                    .flex_col()
                    .gap(5.0);
                let show_n = min(s.domains.len, 3);
                for fi in 0..show_n {
                    facts_rows = facts_rows.child(render_fact_row(ui, t, s.domains[fi], is_zh));
                }
                let facts_vtx = kui::pro_view_transition(ui, key(base, "facts-rows-tx"), domains_key_hash(s), facts_rows);
                kui::pro_fold(ui, key(base, "extracted-facts-fold"), facts_amt, 68.0, facts_vtx)
            } else {
                kui_ui::div(ui)
            };

            kui_ui::div(ui)
                .id_u64(key(base, "crawl-card"))
                .relative()
                .top(4.0 * (1.0 - crawl_amt))
                .opacity(crawl_amt)
                .mt(12.0)
                .w_full()
                .p(10.0)
                .rounded(10.0)
                .bg(t.card)
                .border_1()
                .border_color(t.line)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "crawl-fold-btn"))
                        .role(kgpui::Role.Button)
                        .aria_label(crawl_summary_lbl)
                        .tab_index(0)
                        .expanded(s.crawl_details_open)
                        .w_full()
                        .rounded(4.0)
                        .focus_ring(t.focus)
                        .cursor_pointer()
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
                                .gap(7.0)
                                .child(kui_ui::div(ui).size(6.0).flex_none().rounded_full().bg(t.green))
                                .child(
                                    kui_ui::text_el(ui, crawl_summary_lbl)
                                        .flex_1()
                                        .min_w_0()
                                        .text_size(12.0)
                                        .font_medium()
                                        .text_color(t.ink)
                                        .truncate()
                                )
                        )
                        .child(kui::pro_icon(
                            ui,
                            if s.crawl_details_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                            12.0,
                            t.faint,
                        ))
                )
                .child(
                    kui_ui::div(ui)
                        .mt(7.0)
                        .w_full()
                        .child(kui::pro_spring_bar_keyed(ui, key(base, "left-scan-bar"), left_scan_ratio, t.blue, t.line, 3.0, 999.0))
                )
                .child(facts_fold)
        } else {
            kui_ui::div(ui)
        };

        // Always-reserved `min_h(16)` hint slot to prevent vertical jitter
        var hint_el = kui_ui::div(ui)
            .id_u64(key(base, "hint-slot"))
            .w_full()
            .mt(8.0)
            .min_h(16.0)
            .flex_row()
            .justify_center();
        if !has_error && has_doms {
            hint_el = hint_el.child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Add another domain or press Enter to continue",
                        "可继续添加更多域名，或直接按回车进入下一步",
                    ),
                )
                    .text_size(12.0)
                    .line_height(16.0)
                    .text_color(t.faint)
                    .text_center()
            );
        }

        var wizard_col = kui_ui::div(ui)
            .id_u64(key(base, "left-main"))
            .flex_1()
            .min_h_0()
            .py_pad(24.0)
            .flex_col()
            .items_center()
            .justify_center();
        if narrow {
            wizard_col = wizard_col.w_full().px_pad(20.0);
        } else {
            wizard_col = wizard_col.w_pct(split_ratio).px_pad(left_pad);
        }

        wizard_col.child(
            kui_ui::div(ui)
                .w_full()
                .max_w(440.0)
                .flex_col()
                .items_center()
                .child(step_dashes)
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(ui, "What's your company's website?", "您的公司网站是什么？"),
                    )
                        .w_full()
                        .text_size(24.0)
                        .line_height(32.0)
                        .font_medium()
                        .text_color(t.ink)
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
                                    "Your assistant learns from it. Add your docs or help center, too.",
                                    "助手将从中学习知识，也可同时添加文档站或帮助中心。",
                                ),
                            )
                                .w_full()
                                .text_size(13.0)
                                .line_height(20.0)
                                .text_color(t.muted)
                                .text_center()
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .mt(28.0)
                        .flex_col()
                        .child(input_wrap)
                        .child(chips_row)
                        .child(err_fold)
                        .child(crawl_presence)
                        .child(hint_el)
                )
        )
    };

    // 5. Root container (min_h 540, preview layer beneath top_bar/left_main/footer, plus optional timed toast)
    var root = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .size_full()
        .min_h(540.0)
        .bg(t.bg)
        .text_color(t.ink)
        .text_size(13.0)
        .overflow_hidden()
        .flex_col();

    if !narrow {
        root = root.child(
            render_dashboard_preview(s, ui, base, t, container_w, elapsed_s, elapsed_ms, reduced, is_zh)
        );
    }

    root = root
        .child(top_bar)
        .child(left_main)
        .child(footer);

    if s.toast_message.len > 0 {
        root = root.child(kui::pro_timed_toast(ui, key(base, "obw-toast"), s.toast_timer, s.toast_message));
    }

    root
}

// --- Session-Isolated Demo Entrypoint (previews[16] + ui.preview_slot + begin_demo) ---

var previews: OnboardingWebsiteScreen[16] = [OnboardingWebsiteScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("onboarding-website:preview") {
        s = new("onboarding-website");
    }
    s.render(ui)
}
