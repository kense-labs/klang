// SettingsSecurity — Workspace security settings screen with security posture bar,
// email domain verification & DNS TXT record copy/hint, automatic domain-join & SAML SSO
// monochrome switches (locked until a verified domain exists), two-step verification with
// TOTP notice, anchored floating session-length combobox, copyable SAML SP Audience URI /
// ACS URL + persistent IdP Metadata URL editor, IPv4/IPv6 CIDR allowlist with optional label
// badges, loading skeleton, empty state, and confirmed workspace-wide sign-out danger zone.
// 1:1 source-level pure-K port of KUI registry/src/components/settings_security.rs.

namespace kui_settings_security;

import std;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.clipboard;
import primitives.control;
import primitives.editor;
import primitives.flyout;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const MAX_DOMAINS: i64 = 16;
const MAX_IP_RANGES: i64 = 16;

const INFO_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12 16V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.125 8.25H12M12.25 8.25C12.25 8.11193 12.1381 8 12 8C11.8619 8 11.75 8.11193 11.75 8.25C11.75 8.38807 11.8619 8.5 12 8.5C12.1381 8.5 12.25 8.38807 12.25 8.25Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const SIGN_OUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const CHECK_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.1\"/>";

// --- ElementId & Fixed-Buffer Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn dom_row_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "dom-row"), idx)
}

fn verify_dom_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "verify-dom"), idx)
}

fn remove_dom_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "remove-dom"), idx)
}

fn range_row_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "range-row"), idx)
}

fn remove_range_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "remove-range"), idx)
}

fn sess_opt_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "sess-opt"), idx)
}

fn join_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-join-by-domain-sw"))
}

fn sso_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-sso-required-sw"))
}

fn two_factor_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-two-step-sw"))
}

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(s, 128);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf160(s: const u8[:]) -> u8[..160] {
    var out: u8[..160] = [];
    let n = utf8_clip(s, 160);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(s, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn trim_ws(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == ' ' || s[lo] == '\t' || s[lo] == '\r' || s[lo] == '\n') { lo += 1; }
    while hi > lo && (s[hi - 1] == ' ' || s[hi - 1] == '\t' || s[hi - 1] == '\r' || s[hi - 1] == '\n') { hi -= 1; }
    s[lo..hi]
}

fn is_ascii_alpha(b: u8) -> bool {
    (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z')
}

fn is_ascii_digit(b: u8) -> bool {
    b >= '0' && b <= '9'
}

fn is_ascii_alnum(b: u8) -> bool {
    is_ascii_alpha(b) || is_ascii_digit(b)
}

fn is_ascii_hex(b: u8) -> bool {
    is_ascii_digit(b) || (b >= 'a' && b <= 'f') || (b >= 'A' && b <= 'F')
}

fn to_ascii_lower(b: u8) -> u8 {
    if b >= 'A' && b <= 'Z' { b + 32 } else { b }
}

fn starts_with_bytes(s: const u8[:], prefix: const u8[:]) -> bool {
    if s.len < prefix.len { return false; }
    for i in 0..prefix.len {
        if s[i] != prefix[i] { return false; }
    }
    true
}

fn parse_u8_decimal(s: const u8[:], max_val: i64) -> i64, bool {
    if s.len == 0 || s.len > 4 { return 0, false; }
    var acc: i64 = 0;
    for i in 0..s.len {
        let ch = s[i];
        if !is_ascii_digit(ch) { return 0, false; }
        acc = acc * 10 + (ch - '0');
        if acc > max_val { return 0, false; }
    }
    return acc, true;
}

fn point_in_bounds(b: kui_ui::Bounds, pt: kgpui::Point) -> bool {
    b.size.width > 0.0
        && b.size.height > 0.0
        && pt.x >= b.origin.x
        && pt.x <= b.origin.x + b.size.width
        && pt.y >= b.origin.y
        && pt.y <= b.origin.y + b.size.height
}

// --- Public Data Types, Validation & Events (1:1 Rust Parity) ---

// Email domain registered on a workspace with DNS TXT verification status.
struct SecurityDomain {
    domain: u8[..256] = [],
    verified: bool = false,
}

fn domain_new(domain: const u8[:], verified: bool = false) -> SecurityDomain {
    SecurityDomain {
        domain: buf256(domain),
        verified: verified,
    }
}

// Normalize and validate a raw domain string ("acme.com"), matching SecurityDomain::normalize_and_validate.
fn normalize_and_validate_domain(raw: const u8[:]) -> u8[..256], bool {
    var empty_out: u8[..256] = [];
    let trimmed_raw = trim_ws(raw);
    if trimmed_raw.len == 0 { return empty_out, false; }

    var lower: u8[..256] = [];
    if trimmed_raw.len > 256 { return empty_out, false; }
    for i in 0..trimmed_raw.len {
        lower.push(to_ascii_lower(trimmed_raw[i]));
    }

    var lo: i64 = 0;
    var hi: i64 = lower.len;
    while lo < hi && starts_with_bytes(lower[lo..hi], "https://") {
        lo += 8;
    }
    while lo < hi && starts_with_bytes(lower[lo..hi], "http://") {
        lo += 7;
    }
    while lo < hi && lower[lo] == '@' {
        lo += 1;
    }
    while hi > lo && lower[hi - 1] == '/' {
        hi -= 1;
    }

    let cleaned = lower[lo..hi];
    if cleaned.len == 0 || cleaned.len > 253 {
        return empty_out, false;
    }

    var label_count: i64 = 0;
    var last_start: i64 = 0;
    var last_end: i64 = 0;
    var start: i64 = 0;
    var idx: i64 = 0;
    while idx <= cleaned.len {
        let at_end = idx == cleaned.len;
        if at_end || cleaned[idx] == '.' {
            let lbl_len = idx - start;
            if lbl_len == 0 || lbl_len > 63 {
                return empty_out, false;
            }
            if !is_ascii_alnum(cleaned[start]) || !is_ascii_alnum(cleaned[idx - 1]) {
                return empty_out, false;
            }
            for k in start..idx {
                let ch = cleaned[k];
                if !is_ascii_alnum(ch) && ch != '-' {
                    return empty_out, false;
                }
            }
            last_start = start;
            last_end = idx;
            label_count += 1;
            start = idx + 1;
        }
        idx += 1;
    }

    if label_count < 2 {
        return empty_out, false;
    }

    let tld_len = last_end - last_start;
    if tld_len < 2 {
        return empty_out, false;
    }
    for k in last_start..last_end {
        if !is_ascii_alpha(cleaned[k]) {
            return empty_out, false;
        }
    }

    return buf256(cleaned), true;
}

// Idle timeout before members must sign in again.
enum SessionDuration {
    SevenDays,
    FourteenDays,
    ThirtyDays,
    NinetyDays,
}

fn session_durations_all() -> SessionDuration[4] {
    [
        SessionDuration.SevenDays,
        SessionDuration.FourteenDays,
        SessionDuration.ThirtyDays,
        SessionDuration.NinetyDays,
    ]
}

fn label(d: SessionDuration) -> const u8[:] {
    match d {
        SevenDays => "7 days",
        FourteenDays => "14 days",
        ThirtyDays => "30 days",
        NinetyDays => "90 days",
    }
}

fn label_tr(d: SessionDuration, ui: const kui_ui::Ui&) -> const u8[:] {
    match d {
        SevenDays => kui::tr(ui, "7 days", "7 天"),
        FourteenDays => kui::tr(ui, "14 days", "14 天"),
        ThirtyDays => kui::tr(ui, "30 days", "30 天"),
        NinetyDays => kui::tr(ui, "90 days", "90 天"),
    }
}

fn session_duration_index(d: SessionDuration) -> i64 {
    match d {
        SevenDays => 0,
        FourteenDays => 1,
        ThirtyDays => 2,
        NinetyDays => 3,
    }
}

fn session_duration_at(idx: i64) -> SessionDuration {
    if idx == 0 { return SessionDuration.SevenDays; }
    if idx == 1 { return SessionDuration.FourteenDays; }
    if idx == 3 { return SessionDuration.NinetyDays; }
    SessionDuration.ThirtyDays
}

// Allowed IPv4/IPv6 CIDR network entry in the workspace IP allowlist.
struct IpAllowRange {
    cidr: u8[..64] = [],
    has_label: bool = false,
    label: u8[..64] = [],
}

fn ip_range_new(cidr: const u8[:]) -> IpAllowRange {
    IpAllowRange {
        cidr: buf64(cidr),
        has_label: false,
        label: [],
    }
}

fn with_label(r: IpAllowRange, lbl: const u8[:]) -> IpAllowRange {
    var out = r;
    let trimmed = trim_ws(lbl);
    if trimmed.len > 0 {
        out.has_label = true;
        out.label = buf64(trimmed);
    } else {
        out.has_label = false;
        out.label.resize(0);
    }
    out
}

// Validate IPv4/IPv6 host or CIDR block ("203.0.113.0/24"), normalizing bare hosts to /32 or /128.
// Exact 1:1 port of IpAllowRange::normalize_and_validate.
fn normalize_and_validate_cidr(raw: const u8[:]) -> u8[..64], bool {
    var empty_out: u8[..64] = [];
    let s = trim_ws(raw);
    if s.len == 0 { return empty_out, false; }

    var slash_idx: i64 = -1;
    for i in 0..s.len {
        if s[i] == '/' {
            slash_idx = i;
            break;
        }
    }

    let has_prefix = slash_idx >= 0;
    let addr_part = if has_prefix { trim_ws(s[0..slash_idx]) } else { s };
    let prefix_part = if has_prefix { trim_ws(s[(slash_idx + 1)..s.len]) } else { "" };

    var has_colon = false;
    for i in 0..addr_part.len {
        if addr_part[i] == ':' {
            has_colon = true;
            break;
        }
    }

    if has_colon {
        var prefix: i64 = 128;
        if has_prefix {
            let pv, pok = parse_u8_decimal(prefix_part, 128);
            if !pok { return empty_out, false; }
            prefix = pv;
        }
        if addr_part.len < 2 || addr_part.len > 58 {
            return empty_out, false;
        }
        var lower_addr: u8[..64] = [];
        for i in 0..addr_part.len {
            let ch = addr_part[i];
            if !is_ascii_hex(ch) && ch != ':' {
                return empty_out, false;
            }
            lower_addr.push(to_ascii_lower(ch));
        }
        return buf64(str(lower_addr, "/", prefix)), true;
    }

    // Strict IPv4: 4 decimal octets (0..255, no leading zeros) + optional /0..32 prefix
    var octets: i64[4] = [0, 0, 0, 0];
    var oct_count: i64 = 0;
    var start: i64 = 0;
    var idx: i64 = 0;
    while idx <= addr_part.len {
        let at_end = idx == addr_part.len;
        if at_end || addr_part[idx] == '.' {
            if oct_count >= 4 { return empty_out, false; }
            let part = addr_part[start..idx];
            if part.len == 0 || (part.len > 1 && part[0] == '0') {
                return empty_out, false;
            }
            let val, ok = parse_u8_decimal(part, 255);
            if !ok { return empty_out, false; }
            octets[oct_count] = val;
            oct_count += 1;
            start = idx + 1;
        }
        idx += 1;
    }
    if oct_count != 4 {
        return empty_out, false;
    }

    var prefix: i64 = 32;
    if has_prefix {
        let pv, pok = parse_u8_decimal(prefix_part, 32);
        if !pok { return empty_out, false; }
        prefix = pv;
    }

    return buf64(str(octets[0], ".", octets[1], ".", octets[2], ".", octets[3], "/", prefix)), true;
}

// Complete workspace security settings managed by SettingsSecurityScreen.
struct SecurityValues {
    domains: SecurityDomain[..16] = [],
    dns_verify_token: u8[..128] = [],
    join_by_domain: bool = true,
    sso_required: bool = true,
    two_factor_required: bool = false,
    session_length: SessionDuration = SessionDuration.ThirtyDays,
    audience_uri: u8[..256] = [],
    acs_url: u8[..256] = [],
    metadata_url: u8[..256] = [],
    ip_ranges: IpAllowRange[..16] = [],
}

fn default_domains() -> SecurityDomain[..16] {
    var out: SecurityDomain[..16] = [];
    out.push(domain_new("acme.com", true));
    out.push(domain_new("acme.io", false));
    out
}

fn security_default() -> SecurityValues {
    SecurityValues {
        domains: default_domains(),
        dns_verify_token: buf128("workspace-verify=7f3a9c"),
        join_by_domain: true,
        sso_required: true,
        two_factor_required: false,
        session_length: SessionDuration.ThirtyDays,
        audience_uri: buf256("https://app.workspace.ai/saml/acme"),
        acs_url: buf256("https://app.workspace.ai/saml/acme/acs"),
        metadata_url: buf256("https://acme.okta.com/app/exk4p2/sso/saml/metadata"),
        ip_ranges: [],
    }
}

fn has_verified_domain(v: const SecurityValues&) -> bool {
    for i in 0..v.domains.len {
        if v.domains[i].verified { return true; }
    }
    false
}

fn has_pending_domain(v: const SecurityValues&) -> bool {
    for i in 0..v.domains.len {
        if !v.domains[i].verified { return true; }
    }
    false
}

fn enforce_domain_invariants(v: SecurityValues&) {
    if !v.has_verified_domain() {
        v.join_by_domain = false;
        v.sso_required = false;
    }
}

fn posture_score(v: const SecurityValues&) -> i64 {
    let hv = v.has_verified_domain();
    let sso = v.sso_required && hv;
    var score: i64 = 0;
    if hv { score += 1; }
    if sso { score += 1; }
    if v.two_factor_required { score += 1; }
    if v.ip_ranges.len > 0 { score += 1; }
    score
}

// Account identity displayed at the bottom of the settings sidebar.
struct SettingsSecurityUser {
    name: u8[..128] = [],
    email: u8[..128] = [],
}

fn user_default() -> SettingsSecurityUser {
    SettingsSecurityUser {
        name: buf128("Alex Morgan"),
        email: buf128("alex@acme.com"),
    }
}

fn user_new(name: const u8[:], email: const u8[:]) -> SettingsSecurityUser {
    SettingsSecurityUser {
        name: buf128(name),
        email: buf128(email),
    }
}

// Events emitted by SettingsSecurityScreen.
enum SettingsSecurityEvent {
    Save { security: SecurityValues },
    VerifyDomain { domain: u8[..256] },
    SignOutAll,
    Navigate { label: u8[..64] },
}

enum CopiedField {
    None,
    AudienceUri,
    AcsUrl,
    DnsTxt,
}

// Workspace security settings screen (`settings-security`).
struct SettingsSecurityScreen {
    id_str: const u8[:] = "settings-security",
    shell: kui::AppShell = kui::AppShell {
        id_str: "settings-security-shell",
        preset: kui::AppShellPreset.Settings,
        active_nav: 7,
        back_label: "Settings",
        side_cards: false,
        has_work_area: false,
        panel_open: false,
        ..
    },
    standalone: bool = false,
    loading: bool = false,
    empty: bool = false,
    workspace: u8[..64] = [],
    user: SettingsSecurityUser = SettingsSecurityUser {},
    values: SecurityValues = SecurityValues {},
    adding_domain: bool = false,
    domain_draft: u8[..256] = [],
    adding_range: bool = false,
    range_draft: u8[..256] = [],
    range_label_draft: u8[..64] = [],
    pending_focus_domain: bool = false,
    pending_focus_range: bool = false,
    meta_was_focused: bool = false,
    session_menu_open: bool = false,
    session_highlight: i64 = 2,
    copied_field: CopiedField = CopiedField.None,
    copied_at: f64 = -10.0,
    sign_out_confirm_open: bool = false,
    toast_msg: u8[..160] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    started_at: f64 = -1.0,
    page_width: f32 = 720.0,
    last_vp_w: f32 = 0.0,
    domain_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, disabled: true, .. },
    range_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, disabled: true, .. },
    range_label_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, disabled: true, .. },
    meta_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    events: SettingsSecurityEvent[..12] = [],
}

fn init_editors(s: SettingsSecurityScreen&, base: u64) {
    s.domain_ed = kui::Editor {
        id: key(base, "domain-editor"),
        mode: kui::InputMode.Single,
        disabled: !s.adding_domain,
        ..
    };
    s.range_ed = kui::Editor {
        id: key(base, "range-editor"),
        mode: kui::InputMode.Single,
        disabled: !s.adding_range,
        ..
    };
    s.range_label_ed = kui::Editor {
        id: key(base, "range-label-editor"),
        mode: kui::InputMode.Single,
        disabled: !s.adding_range,
        ..
    };
    s.meta_ed = kui::Editor {
        id: key(base, "metadata-editor"),
        mode: kui::InputMode.Single,
        disabled: !(s.values.sso_required && s.values.has_verified_domain()),
        ..
    };
    kui::set_text(s.domain_ed, s.domain_draft);
    kui::set_text(s.range_ed, s.range_draft);
    kui::set_text(s.range_label_ed, s.range_label_draft);
    kui::set_text(s.meta_ed, s.values.metadata_url);
}

fn init_screen(s: SettingsSecurityScreen&, id: const u8[:]) {
    let base = kui_ui::eid_hash(id);
    s.id_str = id;
    s.shell = kui::app_shell_with_active(
        kui::app_shell_with_preset(
            kui::app_shell_new("settings-security-shell", kui::AppShellLayout.Inset),
            kui::AppShellPreset.Settings,
        ),
        7,
    );
    s.standalone = false;
    s.loading = false;
    s.empty = false;
    s.workspace = buf64("Acme");
    s.user = user_default();
    s.values = security_default();
    s.adding_domain = false;
    s.domain_draft.resize(0);
    s.adding_range = false;
    s.range_draft.resize(0);
    s.range_label_draft.resize(0);
    s.pending_focus_domain = false;
    s.pending_focus_range = false;
    s.meta_was_focused = false;
    s.session_menu_open = false;
    s.session_highlight = 2;
    s.copied_field = CopiedField.None;
    s.copied_at = -10.0;
    s.sign_out_confirm_open = false;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.started_at = -1.0;
    s.page_width = 720.0;
    s.last_vp_w = 0.0;
    s.events.resize(0);
    init_editors(s, base);
}

fn new(id: const u8[:] = "settings-security") -> SettingsSecurityScreen {
    var s = SettingsSecurityScreen {};
    init_screen(s, id);
    s
}

// --- Builders (1:1 Rust Parity) ---

fn with_security(s: SettingsSecurityScreen, sec_in: SecurityValues) -> SettingsSecurityScreen {
    var out = s;
    var sec = sec_in;
    sec.enforce_domain_invariants();
    out.values = sec;
    kui::set_text(out.meta_ed, out.values.metadata_url);
    out.meta_ed.disabled = !(out.values.sso_required && out.values.has_verified_domain());
    out
}

fn with_workspace(s: SettingsSecurityScreen, ws: const u8[:]) -> SettingsSecurityScreen {
    var out = s;
    out.workspace = buf64(ws);
    out
}

fn with_user(s: SettingsSecurityScreen, u: SettingsSecurityUser) -> SettingsSecurityScreen {
    var out = s;
    out.user = u;
    out
}

fn with_loading(s: SettingsSecurityScreen, loading: bool) -> SettingsSecurityScreen {
    var out = s;
    out.loading = loading;
    if loading { out.session_menu_open = false; }
    out
}

fn apply_empty(s: SettingsSecurityScreen&, empty: bool) {
    s.empty = empty;
    if empty {
        s.values.domains.resize(0);
        s.values.ip_ranges.resize(0);
        s.values.enforce_domain_invariants();
    } else if s.values.domains.len == 0 {
        s.values.domains = default_domains();
        s.values.join_by_domain = true;
        s.values.sso_required = true;
    }
    s.meta_ed.disabled = !(s.values.sso_required && s.values.has_verified_domain());
}

fn with_empty(s: SettingsSecurityScreen, empty: bool) -> SettingsSecurityScreen {
    var out = s;
    out.apply_empty(empty);
    out
}

fn with_standalone(s: SettingsSecurityScreen, standalone: bool) -> SettingsSecurityScreen {
    var out = s;
    out.standalone = standalone;
    out
}

// --- Queries & Runtime Mutators (1:1 Rust Parity) ---

fn workspace(s: const SettingsSecurityScreen&) -> const u8[:] {
    s.workspace
}

fn user(s: const SettingsSecurityScreen&) -> const SettingsSecurityUser& {
    s.user
}

fn security(s: const SettingsSecurityScreen&) -> const SecurityValues& {
    s.values
}

fn is_loading(s: const SettingsSecurityScreen&) -> bool {
    s.loading
}

fn set_loading(s: SettingsSecurityScreen&, loading: bool) {
    if s.loading != loading {
        s.loading = loading;
        s.session_menu_open = false;
    }
}

fn is_empty(s: const SettingsSecurityScreen&) -> bool {
    s.empty
}

fn set_empty(s: SettingsSecurityScreen&, empty: bool) {
    s.apply_empty(empty);
}

fn is_sign_out_confirm_open(s: const SettingsSecurityScreen&) -> bool {
    s.sign_out_confirm_open
}

fn emit(s: SettingsSecurityScreen&, ev: SettingsSecurityEvent) {
    if s.events.len >= 12 {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const SettingsSecurityScreen&) -> const SettingsSecurityEvent[:] {
    s.events
}

fn clear_events(s: SettingsSecurityScreen&) {
    s.events.resize(0);
}

fn show_toast(s: SettingsSecurityScreen&, msg: const u8[:]) {
    s.toast_msg = buf160(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn emit_saved(s: SettingsSecurityScreen&, msg: const u8[:]) {
    s.show_toast(msg);
    s.emit(SettingsSecurityEvent.Save { security: s.values });
}

fn tr_lang(chinese: bool, en: const u8[:], zh: const u8[:]) -> const u8[:] {
    if chinese { zh } else { en }
}

fn open_add_domain(s: SettingsSecurityScreen&) {
    s.adding_domain = true;
    s.domain_draft.resize(0);
    s.domain_ed.disabled = false;
    kui::set_text(s.domain_ed, "");
    s.pending_focus_domain = true;
}

fn cancel_add_domain(s: SettingsSecurityScreen&) {
    s.adding_domain = false;
    s.domain_draft.resize(0);
    s.domain_ed.disabled = true;
    kui::set_text(s.domain_ed, "");
    s.pending_focus_domain = false;
}

fn add_domain(s: SettingsSecurityScreen&, raw: const u8[:], chinese: bool = false) -> bool {
    let clean, ok = normalize_and_validate_domain(raw);
    if !ok {
        s.show_toast(tr_lang(
            chinese,
            "Enter a valid domain such as company.com",
            "请输入有效的企业域名（例如 company.com）",
        ));
        return false;
    }
    for i in 0..s.values.domains.len {
        if s.values.domains[i].domain == clean {
            s.show_toast(tr_lang(chinese, "That domain is already listed", "该域名已在列表中"));
            return false;
        }
    }
    if s.values.domains.len >= MAX_DOMAINS {
        s.show_toast(tr_lang(chinese, "Maximum of 16 domains reached", "最多支持添加 16 个企业域名"));
        return false;
    }
    s.empty = false;
    s.adding_domain = false;
    s.domain_draft.resize(0);
    s.domain_ed.disabled = true;
    kui::set_text(s.domain_ed, "");
    s.pending_focus_domain = false;
    s.values.domains.push(domain_new(clean, false));
    s.emit_saved(tr_lang(
        chinese,
        "Domain added – add the TXT record to verify",
        "已添加域名——请配置 TXT 解析记录后点击验证",
    ));
    true
}

fn verify_domain(s: SettingsSecurityScreen&, domain: const u8[:], chinese: bool = false) -> bool {
    for i in 0..s.values.domains.len {
        if s.values.domains[i].domain == domain && !s.values.domains[i].verified {
            s.values.domains[i].verified = true;
            let dom_copy = s.values.domains[i].domain;
            s.emit(SettingsSecurityEvent.VerifyDomain { domain: dom_copy });
            s.emit_saved(str(dom_copy, " ", tr_lang(chinese, "verified", "已完成验证")));
            return true;
        }
    }
    false
}

fn remove_domain(s: SettingsSecurityScreen&, domain: const u8[:], chinese: bool = false) -> bool {
    var pos: i64 = -1;
    for i in 0..s.values.domains.len {
        if s.values.domains[i].domain == domain {
            pos = i;
            break;
        }
    }
    if pos < 0 { return false; }
    for i in (pos + 1)..s.values.domains.len {
        s.values.domains[i - 1] = s.values.domains[i];
    }
    s.values.domains.resize(s.values.domains.len - 1);
    s.values.enforce_domain_invariants();
    s.meta_ed.disabled = !(s.values.sso_required && s.values.has_verified_domain());
    s.emit_saved(tr_lang(chinese, "Domain removed", "已移除该域名"));
    true
}

fn toggle_join_by_domain(s: SettingsSecurityScreen&, chinese: bool = false) -> bool {
    if !s.values.has_verified_domain() {
        s.show_toast(tr_lang(
            chinese,
            "Verify an email domain first to enable joining by domain",
            "请先验证至少一个企业邮箱域名后再开启",
        ));
        return false;
    }
    s.values.join_by_domain = !s.values.join_by_domain;
    let msg = if s.values.join_by_domain {
        tr_lang(chinese, "Join by domain enabled", "已允许凭已验证域名自动加入")
    } else {
        tr_lang(chinese, "Join by domain disabled", "已关闭凭域名自动加入")
    };
    s.emit_saved(msg);
    true
}

fn toggle_sso_required(s: SettingsSecurityScreen&, chinese: bool = false) -> bool {
    if !s.values.has_verified_domain() {
        s.show_toast(tr_lang(
            chinese,
            "Verify an email domain first to require single sign-on",
            "请先验证至少一个企业邮箱域名后再开启单点登录",
        ));
        return false;
    }
    s.values.sso_required = !s.values.sso_required;
    s.meta_ed.disabled = !s.values.sso_required;
    let msg = if s.values.sso_required {
        tr_lang(chinese, "SAML single sign-on required", "已要求使用 SAML 单点登录")
    } else {
        tr_lang(chinese, "SAML single sign-on optional", "已关闭强制 SAML 单点登录")
    };
    s.emit_saved(msg);
    true
}

fn toggle_two_factor(s: SettingsSecurityScreen&, chinese: bool = false) {
    s.values.two_factor_required = !s.values.two_factor_required;
    let msg = if s.values.two_factor_required {
        tr_lang(chinese, "Two-step verification required", "已强制启用两步验证")
    } else {
        tr_lang(chinese, "Two-step verification optional", "已关闭强制两步验证")
    };
    s.emit_saved(msg);
}

fn set_session_length(s: SettingsSecurityScreen&, duration: SessionDuration, chinese: bool = false) {
    s.session_menu_open = false;
    if s.values.session_length != duration {
        s.values.session_length = duration;
        s.emit_saved(tr_lang(chinese, "Session length updated", "会话有效期已更新"));
    }
}

fn commit_metadata_url(s: SettingsSecurityScreen&, url: const u8[:], chinese: bool = false) -> bool {
    let trimmed = buf256(trim_ws(url));
    if s.values.metadata_url != trimmed {
        s.values.metadata_url = trimmed;
        kui::set_text(s.meta_ed, s.values.metadata_url);
        s.emit_saved(tr_lang(
            chinese,
            "Identity provider metadata saved",
            "身份提供商元数据地址已保存",
        ));
        return true;
    }
    false
}

fn open_add_range(s: SettingsSecurityScreen&) {
    s.adding_range = true;
    s.range_draft.resize(0);
    s.range_label_draft.resize(0);
    s.range_ed.disabled = false;
    s.range_label_ed.disabled = false;
    kui::set_text(s.range_ed, "");
    kui::set_text(s.range_label_ed, "");
    s.pending_focus_range = true;
}

fn cancel_add_range(s: SettingsSecurityScreen&) {
    s.adding_range = false;
    s.range_draft.resize(0);
    s.range_label_draft.resize(0);
    s.range_ed.disabled = true;
    s.range_label_ed.disabled = true;
    kui::set_text(s.range_ed, "");
    kui::set_text(s.range_label_ed, "");
    s.pending_focus_range = false;
}

fn add_ip_range_with_label(
    s: SettingsSecurityScreen&,
    raw: const u8[:],
    lbl: const u8[:],
    chinese: bool = false,
) -> bool {
    let cidr, ok = normalize_and_validate_cidr(raw);
    if !ok {
        s.show_toast(tr_lang(
            chinese,
            "Enter a valid CIDR range such as 203.0.113.0/24",
            "请输入有效的 CIDR 网段（例如 203.0.113.0/24）",
        ));
        return false;
    }
    for i in 0..s.values.ip_ranges.len {
        if s.values.ip_ranges[i].cidr == cidr {
            s.show_toast(tr_lang(chinese, "That IP range is already allowed", "该 IP 网段已在白名单中"));
            return false;
        }
    }
    if s.values.ip_ranges.len >= MAX_IP_RANGES {
        s.show_toast(tr_lang(chinese, "Maximum of 16 IP ranges reached", "最多支持添加 16 条 IP 白名单网段"));
        return false;
    }
    s.empty = false;
    s.adding_range = false;
    s.range_draft.resize(0);
    s.range_label_draft.resize(0);
    s.range_ed.disabled = true;
    s.range_label_ed.disabled = true;
    kui::set_text(s.range_ed, "");
    kui::set_text(s.range_label_ed, "");
    s.pending_focus_range = false;
    let entry = ip_range_new(cidr).with_label(lbl);
    s.values.ip_ranges.push(entry);
    s.emit_saved(tr_lang(chinese, "IP range added", "已添加 IP 白名单网段"));
    true
}

fn add_ip_range(s: SettingsSecurityScreen&, raw: const u8[:], chinese: bool = false) -> bool {
    s.add_ip_range_with_label(raw, "", chinese)
}

fn remove_ip_range(s: SettingsSecurityScreen&, cidr: const u8[:], chinese: bool = false) -> bool {
    var pos: i64 = -1;
    for i in 0..s.values.ip_ranges.len {
        if s.values.ip_ranges[i].cidr == cidr {
            pos = i;
            break;
        }
    }
    if pos < 0 { return false; }
    for i in (pos + 1)..s.values.ip_ranges.len {
        s.values.ip_ranges[i - 1] = s.values.ip_ranges[i];
    }
    s.values.ip_ranges.resize(s.values.ip_ranges.len - 1);
    s.emit_saved(tr_lang(chinese, "IP range removed", "已移除 IP 白名单网段"));
    true
}

fn open_sign_out_confirm(s: SettingsSecurityScreen&) {
    s.sign_out_confirm_open = true;
}

fn cancel_sign_out_confirm(s: SettingsSecurityScreen&) {
    s.sign_out_confirm_open = false;
}

fn confirm_sign_out_all(s: SettingsSecurityScreen&, chinese: bool = false) {
    s.sign_out_confirm_open = false;
    s.show_toast(tr_lang(
        chinese,
        "Every workspace session has been signed out",
        "已强制退出工作区内所有活跃会话",
    ));
    s.emit(SettingsSecurityEvent.SignOutAll);
}

fn copy_field(s: SettingsSecurityScreen&, ui: kui_ui::Ui&, field: CopiedField) {
    let copied_ok = match field {
        AudienceUri => kui::clipboard_write(ui, s.values.audience_uri),
        AcsUrl => kui::clipboard_write(ui, s.values.acs_url),
        DnsTxt => kui::clipboard_write(ui, s.values.dns_verify_token),
        None => false,
    };
    if !copied_ok { return; }
    s.copied_field = field;
    s.copied_at = kui_ui::now_secs();
    let msg = match field {
        AudienceUri => kui::tr(ui, "Audience URI copied", "已复制 Audience URI"),
        AcsUrl => kui::tr(ui, "ACS URL copied", "已复制 ACS URL"),
        DnsTxt => kui::tr(ui, "DNS TXT record copied", "已复制 DNS TXT 记录"),
        None => "",
    };
    s.show_toast(msg);
}

// --- Frame Update (Input, Editors, Dropdown, Switches, Keyboard Priority Chain) ---

fn ensure_editors(s: SettingsSecurityScreen&, base: u64) {
    let dom_eid = key(base, "domain-editor");
    if s.domain_ed.id != dom_eid {
        init_editors(s, base);
    }
}

fn update(s: SettingsSecurityScreen&, ui: kui_ui::Ui&, base: u64) {
    s.ensure_editors(base);
    if s.started_at < 0.0 {
        s.started_at = kui_ui::now_secs();
    }

    // Expire copied feedback after 1.8s unconditionally (even under reduced_motion)
    if s.copied_field != CopiedField.None {
        if (kui_ui::now_secs() - s.copied_at) > 1.8 {
            s.copied_field = CopiedField.None;
        } else {
            ui.request_animation_frame();
        }
    }

    if s.loading {
        return;
    }

    // Sync editor enable flags with current visibility
    let sso_active = s.values.sso_required && s.values.has_verified_domain();
    s.domain_ed.disabled = !s.adding_domain;
    s.range_ed.disabled = !s.adding_range;
    s.range_label_ed.disabled = !s.adding_range;
    s.meta_ed.disabled = !sso_active;

    // Apply deferred auto-focus from programmatic open_add_domain / open_add_range
    if s.pending_focus_domain && s.adding_domain {
        ui.set_focus(s.domain_ed.id, false);
        s.pending_focus_domain = false;
    }
    if s.pending_focus_range && s.adding_range {
        ui.set_focus(s.range_ed.id, false);
        s.pending_focus_range = false;
    }

    // 1. Process persistent text editors BEFORE button clicks so Return-activated
    //    buttons (Add domain / Add range) never double-submit newly focused editors.
    var esc_consumed = false;

    if s.adding_domain {
        let dom_ev = kui::edit_input(s.domain_ed, ui);
        if dom_ev == kui::EditEvent.Changed {
            s.domain_draft = s.domain_ed.value;
        } else if dom_ev == kui::EditEvent.Submitted {
            let raw_dom = s.domain_ed.value;
            if s.add_domain(raw_dom, ui.chinese) && ui.is_focused(s.domain_ed.id) {
                ui.clear_focus();
            }
        } else if dom_ev == kui::EditEvent.Cancelled {
            s.cancel_add_domain();
            if ui.is_focused(s.domain_ed.id) { ui.clear_focus(); }
            esc_consumed = true;
        }
    }

    if s.adding_range {
        let rng_ev = kui::edit_input(s.range_ed, ui);
        if rng_ev == kui::EditEvent.Changed {
            s.range_draft = s.range_ed.value;
        } else if rng_ev == kui::EditEvent.Submitted {
            let raw_rng = s.range_ed.value;
            let raw_lbl = s.range_label_ed.value;
            if s.add_ip_range_with_label(raw_rng, raw_lbl, ui.chinese) && ui.is_focused(s.range_ed.id) {
                ui.clear_focus();
            }
        } else if rng_ev == kui::EditEvent.Cancelled {
            s.cancel_add_range();
            if ui.is_focused(s.range_ed.id) { ui.clear_focus(); }
            esc_consumed = true;
        }

        if s.adding_range {
            let lbl_ev = kui::edit_input(s.range_label_ed, ui);
            if lbl_ev == kui::EditEvent.Changed {
                s.range_label_draft = buf64(s.range_label_ed.value);
            } else if lbl_ev == kui::EditEvent.Submitted {
                let raw_rng = s.range_ed.value;
                let raw_lbl = s.range_label_ed.value;
                if s.add_ip_range_with_label(raw_rng, raw_lbl, ui.chinese) && ui.is_focused(s.range_label_ed.id) {
                    ui.clear_focus();
                }
            } else if lbl_ev == kui::EditEvent.Cancelled {
                s.cancel_add_range();
                if ui.is_focused(s.range_label_ed.id) { ui.clear_focus(); }
                esc_consumed = true;
            }
        }
    }

    let meta_focused_now = sso_active && ui.is_focused(s.meta_ed.id);
    if sso_active {
        let meta_ev = kui::edit_input(s.meta_ed, ui);
        if meta_ev == kui::EditEvent.Submitted {
            let val = s.meta_ed.value;
            let _ = s.commit_metadata_url(val, ui.chinese);
        }
    }
    if s.meta_was_focused && !meta_focused_now {
        let val = s.meta_ed.value;
        let _ = s.commit_metadata_url(val, ui.chinese);
    }
    s.meta_was_focused = meta_focused_now;

    // 2. Session length dropdown & page-level Escape keyboard chain
    let shell_overlay_open = !s.standalone && (
        s.shell.cmd_open
        || s.shell.ws_menu_open
        || s.shell.user_menu_open
        || s.shell.mobile_side_open
    );
    var menu_key_handled = false;
    if !shell_overlay_open {
        for i in 0..ui.events.len {
            let ev = ui.events[i];
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                let has_mod = ev.ctrl || ev.meta || ev.alt;
                if s.session_menu_open {
                    if k == "Escape" {
                        s.session_menu_open = false;
                        menu_key_handled = true;
                        esc_consumed = true;
                    } else if k == "Down" || k == "ArrowDown" || (!has_mod && (k == "j" || k == "J")) {
                        s.session_highlight = (s.session_highlight + 1) % 4;
                        menu_key_handled = true;
                    } else if k == "Up" || k == "ArrowUp" || (!has_mod && (k == "k" || k == "K")) {
                        s.session_highlight = (s.session_highlight + 3) % 4;
                        menu_key_handled = true;
                    } else if k == "Return" || k == "Enter" {
                        s.set_session_length(session_duration_at(s.session_highlight), ui.chinese);
                        menu_key_handled = true;
                    }
                } else if k == "Escape" && !esc_consumed {
                    if s.sign_out_confirm_open {
                        s.cancel_sign_out_confirm();
                        esc_consumed = true;
                    } else if s.adding_domain {
                        s.cancel_add_domain();
                        if ui.is_focused(s.domain_ed.id) { ui.clear_focus(); }
                        esc_consumed = true;
                    } else if s.adding_range {
                        s.cancel_add_range();
                        if ui.is_focused(s.range_ed.id) || ui.is_focused(s.range_label_ed.id) {
                            ui.clear_focus();
                        }
                        esc_consumed = true;
                    }
                }
            }
        }
    }

    // 3. Anchored Session length dropdown option hover/click & click-outside dismissal
    let sess_trg_eid = key(base, "session-length-select");
    let sess_scrim_eid = key(base, "session-scrim");
    if s.session_menu_open {
        let moved = ui.has_mouse_move();
        for idx in 0..4 {
            let oid = sess_opt_eid(base, idx);
            if moved && ui.is_hovered(oid) {
                s.session_highlight = idx;
            }
            if ui.was_clicked(oid) {
                s.set_session_length(session_duration_at(idx), ui.chinese);
                menu_key_handled = true;
                break;
            }
        }
        if !menu_key_handled && ui.was_clicked(sess_scrim_eid) {
            s.session_menu_open = false;
            menu_key_handled = true;
        }
    }
    if !menu_key_handled && ui.was_clicked(sess_trg_eid) {
        s.session_menu_open = !s.session_menu_open;
        if s.session_menu_open {
            s.session_highlight = session_duration_index(s.values.session_length);
            if ui.is_focused(s.domain_ed.id) || ui.is_focused(s.range_ed.id) || ui.is_focused(s.range_label_ed.id) {
                ui.clear_focus();
            }
        }
    }

    // 4. Outer box padding clicks focus corresponding embedded editor
    if s.adding_domain && ui.was_clicked(key(base, "domain-box")) {
        ui.set_focus(s.domain_ed.id, false);
    }
    if s.adding_range && ui.was_clicked(key(base, "range-box")) {
        ui.set_focus(s.range_ed.id, false);
    }
    if s.adding_range && ui.was_clicked(key(base, "range-label-box")) {
        ui.set_focus(s.range_label_ed.id, false);
    }
    if sso_active && ui.was_clicked(key(base, "meta-box")) {
        ui.set_focus(s.meta_ed.id, false);
    }

    // 5. Monochrome switches (handled BEFORE pro_switch_aria renders, clearing ui.clicked_eid
    //    so locked switches NEVER flip ON even for 1 frame when !has_verified_domain)
    let join_eid = join_switch_eid(s.id_str);
    if ui.was_clicked(join_eid) {
        let _ = s.toggle_join_by_domain(ui.chinese);
        ui.clicked_eid = 0;
    }
    let sso_eid = sso_switch_eid(s.id_str);
    if ui.was_clicked(sso_eid) {
        let _ = s.toggle_sso_required(ui.chinese);
        ui.clicked_eid = 0;
    }
    let tfa_eid = two_factor_switch_eid(s.id_str);
    if ui.was_clicked(tfa_eid) {
        s.toggle_two_factor(ui.chinese);
        ui.clicked_eid = 0;
    }

    // 6. Email domains actions (Add / Cancel / Submit / Verify / Remove / Copy DNS TXT)
    if ui.was_clicked(key(base, "add-domain-btn")) || ui.was_clicked(key(base, "empty-add-domain-btn")) {
        s.open_add_domain();
        ui.set_focus(s.domain_ed.id, false);
        s.pending_focus_domain = false;
    }
    if s.adding_domain && ui.was_clicked(key(base, "cancel-add-domain")) {
        s.cancel_add_domain();
        if ui.is_focused(s.domain_ed.id) { ui.clear_focus(); }
    }
    if s.adding_domain && ui.was_clicked(key(base, "submit-add-domain")) {
        let raw_dom = s.domain_ed.value;
        if s.add_domain(raw_dom, ui.chinese) && ui.is_focused(s.domain_ed.id) {
            ui.clear_focus();
        }
    }
    if s.values.has_pending_domain() && ui.was_clicked(key(base, "copy-dns-txt")) {
        s.copy_field(ui, CopiedField.DnsTxt);
    }

    var verify_idx: i64 = -1;
    var remove_dom_idx: i64 = -1;
    for idx in 0..s.values.domains.len {
        if ui.was_clicked(verify_dom_eid(base, idx)) {
            verify_idx = idx;
            break;
        }
        if ui.was_clicked(remove_dom_eid(base, idx)) {
            remove_dom_idx = idx;
            break;
        }
    }
    if verify_idx >= 0 {
        let dom_copy = s.values.domains[verify_idx].domain;
        let _ = s.verify_domain(dom_copy, ui.chinese);
    } else if remove_dom_idx >= 0 {
        let dom_copy = s.values.domains[remove_dom_idx].domain;
        let _ = s.remove_domain(dom_copy, ui.chinese);
    }

    // 7. Identity provider copy buttons
    if sso_active && ui.was_clicked(key(base, "copy-audience")) {
        s.copy_field(ui, CopiedField.AudienceUri);
    }
    if sso_active && ui.was_clicked(key(base, "copy-acs")) {
        s.copy_field(ui, CopiedField.AcsUrl);
    }

    // 8. IP allowlist actions (Add / Cancel / Submit / Remove)
    if ui.was_clicked(key(base, "add-range-btn")) || ui.was_clicked(key(base, "empty-add-range-btn")) {
        s.open_add_range();
        ui.set_focus(s.range_ed.id, false);
        s.pending_focus_range = false;
    }
    if s.adding_range && ui.was_clicked(key(base, "cancel-add-range")) {
        s.cancel_add_range();
        if ui.is_focused(s.range_ed.id) || ui.is_focused(s.range_label_ed.id) {
            ui.clear_focus();
        }
    }
    if s.adding_range && ui.was_clicked(key(base, "submit-add-range")) {
        let raw_rng = s.range_ed.value;
        let raw_lbl = s.range_label_ed.value;
        if s.add_ip_range_with_label(raw_rng, raw_lbl, ui.chinese)
            && (ui.is_focused(s.range_ed.id) || ui.is_focused(s.range_label_ed.id))
        {
            ui.clear_focus();
        }
    }

    var remove_rng_idx: i64 = -1;
    for idx in 0..s.values.ip_ranges.len {
        if ui.was_clicked(remove_range_eid(base, idx)) {
            remove_rng_idx = idx;
            break;
        }
    }
    if remove_rng_idx >= 0 {
        let cidr_copy = s.values.ip_ranges[remove_rng_idx].cidr;
        let _ = s.remove_ip_range(cidr_copy, ui.chinese);
    }

    // 9. Danger zone actions
    if ui.was_clicked(key(base, "sign-out-everyone-btn")) {
        if s.sign_out_confirm_open {
            s.cancel_sign_out_confirm();
        } else {
            s.open_sign_out_confirm();
        }
    }
    if ui.was_clicked(key(base, "cancel-sign-out-all-btn")) {
        s.cancel_sign_out_confirm();
    }
    if ui.was_clicked(key(base, "confirm-sign-out-all-btn")) {
        s.confirm_sign_out_all(ui.chinese);
    }
}

// --- Extracted UI Builders (Compiler-Safe Outside Loops) ---

fn ss_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label_txt: const u8[:],
    style_kind: kui::ProBtnStyle,
    has_icon: bool,
    icon: kui::ProIcon,
    p: kui::ProPalette,
) -> kui_ui::El {
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var el = kui_ui::div(ui)
        .h(28.0)
        .px_pad(9.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c);
    if eid != 0 {
        el = el
            .id_u64(eid)
            .role(kgpui::Role.Button)
            .aria_label(label_txt)
            .tab_index(0)
            .hover_bg(hov_c)
            .cursor_pointer()
            .focus_ring(p.focus);
    }
    if bc.a > 0.001 {
        el = el.border_1().border_color(bc);
    }
    if has_icon {
        el = el.child(kui::pro_icon(ui, icon, 13.0, fg_c));
    }
    el.child(
        kui_ui::text_el(ui, label_txt)
            .text_size(12.5)
            .font_medium()
            .text_color(fg_c)
            .whitespace_nowrap(),
    )
}

fn render_empty_block(
    ui: kui_ui::Ui&,
    icon: kui::ProIcon,
    title: const u8[:],
    caption: const u8[:],
    btn_eid: u64,
    btn_label: const u8[:],
    frame_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .w_full()
        .mt(12.0)
        .py_pad(48.0)
        .px_pad(24.0)
        .rounded(12.0)
        .bg(frame_bg)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .items_center()
        .child(
            kui_ui::div(ui)
                .size(42.0)
                .rounded(11.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, icon, 18.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, title)
                .mt(16.0)
                .text_size(13.0)
                .line_height(20.0)
                .font_medium()
                .text_color(p.strong)
                .text_center(),
        )
        .child(
            kui_ui::text_el(ui, caption)
                .mt(4.0)
                .max_w(430.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.muted)
                .text_center(),
        )
        .child(
            kui_ui::div(ui)
                .mt(18.0)
                .child(ss_btn(ui, btn_eid, btn_label, kui::ProBtnStyle.Secondary, true, kui::ProIcon.Plus, p)),
        )
}

fn render_domain_row(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    dom: const SecurityDomain&,
    narrow: bool,
    menu_open: bool,
    tile_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let row_eid = dom_row_eid(base, idx);
    let ver_eid = verify_dom_eid(base, idx);
    let rem_eid = remove_dom_eid(base, idx);

    let row_b = ui.bounds_of(row_eid);
    let row_hovered = !menu_open && (
        ui.is_hovered(row_eid)
        || ui.is_hovered(rem_eid)
        || ui.is_hovered(ver_eid)
        || ui.is_focused(rem_eid)
        || point_in_bounds(row_b, ui.mouse_pos)
    );

    let badge = if dom.verified {
        kui_ui::div(ui)
            .px_pad(7.0)
            .py_pad(1.0)
            .rounded_full()
            .bg(p.green_soft)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Verified", "已验证"))
                    .text_size(11.5)
                    .line_height(18.0)
                    .font_medium()
                    .text_color(p.green_ink)
                    .whitespace_nowrap(),
            )
    } else {
        kui_ui::div(ui)
            .px_pad(7.0)
            .py_pad(1.0)
            .rounded_full()
            .bg(p.chip)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Pending", "待验证"))
                    .text_size(11.5)
                    .line_height(18.0)
                    .font_medium()
                    .text_color(p.muted)
                    .whitespace_nowrap(),
            )
    };

    let remove_aria = str(kui::tr(ui, "Remove ", "移除域名："), dom.domain);
    let remove_btn = kui_ui::div(ui)
        .id_u64(rem_eid)
        .role(kgpui::Role.Button)
        .aria_label(remove_aria)
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .rounded(7.0)
        .opacity(if row_hovered { 1.0 } else { 0.0 })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted));

    var right_acts = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
    if !dom.verified {
        right_acts = right_acts.child(ss_btn(
            ui,
            ver_eid,
            kui::tr(ui, "Verify", "验证"),
            kui::ProBtnStyle.Secondary,
            false,
            kui::ProIcon.Plus,
            p,
        ));
    }
    right_acts = right_acts.child(remove_btn);

    var row = kui_ui::div(ui)
        .id_u64(row_eid)
        .min_h(52.0)
        .py_pad(10.0)
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .size(28.0)
                        .flex_none()
                        .rounded(8.0)
                        .bg(tile_bg)
                        .border_1()
                        .border_color(p.line_strong)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted)),
                )
                .child(
                    kui_ui::text_el(ui, dom.domain)
                        .truncate()
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.strong),
                )
                .child(badge),
        )
        .child(right_acts);
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_range_row(
    ui: kui_ui::Ui&,
    base: u64,
    idx: i64,
    item: const IpAllowRange&,
    narrow: bool,
    menu_open: bool,
    tile_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let row_eid = range_row_eid(base, idx);
    let rem_eid = remove_range_eid(base, idx);

    let row_b = ui.bounds_of(row_eid);
    let row_hovered = !menu_open && (
        ui.is_hovered(row_eid)
        || ui.is_hovered(rem_eid)
        || ui.is_focused(rem_eid)
        || point_in_bounds(row_b, ui.mouse_pos)
    );

    let rem_aria = str(kui::tr(ui, "Remove ", "移除网段："), item.cidr);
    let remove_btn = kui_ui::div(ui)
        .id_u64(rem_eid)
        .role(kgpui::Role.Button)
        .aria_label(rem_aria)
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .rounded(7.0)
        .opacity(if row_hovered { 1.0 } else { 0.0 })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted));

    var left_row = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(28.0)
                .flex_none()
                .rounded(8.0)
                .bg(tile_bg)
                .border_1()
                .border_color(p.line_strong)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Shield, 15.0, p.muted)),
        )
        .child(
            kui_ui::text_el(ui, item.cidr)
                .font_mono()
                .text_size(12.5)
                .text_color(p.strong)
                .whitespace_nowrap(),
        );
    if item.has_label && item.label.len > 0 {
        left_row = left_row.child(
            kui_ui::div(ui)
                .px_pad(7.0)
                .py_pad(1.0)
                .rounded_full()
                .bg(p.chip)
                .child(
                    kui_ui::text_el(ui, item.label)
                        .text_size(11.5)
                        .font_medium()
                        .text_color(p.muted)
                        .whitespace_nowrap(),
                ),
        );
    }

    var row = kui_ui::div(ui)
        .id_u64(row_eid)
        .min_h(52.0)
        .py_pad(10.0)
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(16.0)
        .child(left_row)
        .child(remove_btn);
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_copy_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    copied: bool,
    btn_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Copy value", "复制地址"))
        .tab_index(0)
        .h(28.0)
        .pl(8.0)
        .pr(10.0)
        .rounded(6.0)
        .bg(btn_bg)
        .border_1()
        .border_color(p.line_strong)
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .child(if copied {
            kui_ui::svg_el(ui, CHECK_SVG, 14.0, 24.0, p.green_ink)
        } else {
            kui::pro_icon(ui, kui::ProIcon.Copy, 14.0, p.muted)
        })
        .child(
            kui_ui::text_el(
                ui,
                if copied {
                    kui::tr(ui, "Copied", "已复制")
                } else {
                    kui::tr(ui, "Copy", "复制")
                },
            )
            .text_size(12.5)
            .font_medium()
            .text_color(if copied { p.green_ink } else { p.ink })
            .whitespace_nowrap(),
        )
}

fn render_session_option(
    ui: kui_ui::Ui&,
    oid: u64,
    interactive: bool,
    opt_label: const u8[:],
    selected: bool,
    highlighted: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .min_h(32.0)
        .px_pad(10.0)
        .py_pad(5.0)
        .rounded(6.0)
        .bg(if highlighted { p.hover } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0);
    if interactive {
        row = row
            .id_u64(oid)
            .role(kgpui::Role.ListBoxOption)
            .aria_label(opt_label)
            .selected(selected)
            .hover_bg(p.hover)
            .cursor_pointer();
    }
    row = row.child(
        kui_ui::text_el(ui, opt_label)
            .flex_1()
            .min_w_0()
            .truncate()
            .text_size(13.0)
            .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
            .text_color(p.ink)
            .whitespace_nowrap(),
    );
    if selected {
        row = row.child(kui_ui::svg_el(ui, CHECK_SVG, 14.0, 24.0, p.ink));
    }
    row
}

fn render_session_dropdown(
    s: const SettingsSecurityScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    is_open: bool,
    pop_amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let anchor = ui.bounds_of(key(base, "session-length-select"));
    let menu_w = max(180.0, anchor.size.width);
    let est_h: f32 = 4.0 * 32.0 + 8.0;
    let pos = kui::place_flyout(
        anchor,
        menu_w,
        est_h,
        ui.viewport_w,
        ui.viewport_h,
        kui::FlyoutSide.Bottom,
        kui::FlyoutAlign.Start,
        5.0,
        10.0,
    );
    let page_b = ui.bounds_of(key(base, "page-root"));
    let local_x = if page_b.size.width > 0.0 { pos.x - page_b.origin.x } else { pos.x };
    let local_y = if page_b.size.height > 0.0 { pos.y - page_b.origin.y } else { pos.y };
    let menu_bg = if p.dark { kui_ui::rgb(0x1f1f22) } else { kui_ui::rgb(0xffffff) };

    var list = kui_ui::div(ui).flex_col().gap(1.0);
    if is_open {
        list = list.id_u64(key(base, "session-listbox")).role(kgpui::Role.ListBox);
    }
    let durations = session_durations_all();
    for idx in 0..4 {
        let dur = durations[idx];
        let sel = s.values.session_length == dur;
        list = list.child(render_session_option(
            ui,
            sess_opt_eid(base, idx),
            is_open,
            dur.label_tr(ui),
            sel,
            s.session_highlight == idx,
            p,
        ));
    }

    var panel = kui_ui::div(ui)
        .w(menu_w)
        .p(4.0)
        .rounded(10.0)
        .bg(menu_bg)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .child(list);
    if is_open {
        panel = panel.id_u64(key(base, "session-popover"));
    }

    kui_ui::div(ui)
        .absolute()
        .overlay()
        .z_index(22)
        .left(local_x)
        .top(local_y - 4.0 * (1.0 - pop_amt))
        .opacity(pop_amt)
        .child(panel)
}

// --- Loading Skeleton (Exact 1:1 Port of settings_security.rs:1206-1390) ---

fn render_skel_dom_row(ui: kui_ui::Ui&, idx: i64, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let p_off = phase + 0.12 + idx * 0.06;
    var row = kui_ui::div(ui)
        .min_h(52.0)
        .py_pad(10.0)
        .pl(16.0)
        .pr(12.0)
        .flex_row()
        .items_center()
        .justify_between()
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 28.0, 28.0, 8.0, p_off))
                .child(kui::pro_skeleton_bar_shimmer(ui, 78.0, 12.0, 4.0, p_off + 0.02))
                .child(kui::pro_skeleton_bar_shimmer(ui, 56.0, 18.0, 9.0, p_off + 0.04)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 52.0, 26.0, 6.0, p_off + 0.06));
    if idx > 0 { row = row.border_t_1().border_color(p.line); }
    row
}

fn render_skel_signin_row(ui: kui_ui::Ui&, idx: i64, narrow: bool, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let p_off = phase + 0.44 + idx * 0.07;
    let sub_w: f32 = if narrow { 180.0 } else { 242.0 };
    var row = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(10.0)
        .pl(16.0)
        .pr(12.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 156.0, 12.0, 4.0, p_off))
                .child(kui::pro_skeleton_bar_shimmer(ui, sub_w, 10.0, 4.0, p_off + 0.03)),
        )
        .child(if idx == 2 {
            kui::pro_skeleton_bar_shimmer(ui, if narrow { 120.0 } else { 160.0 }, 32.0, 7.0, p_off + 0.05)
        } else {
            kui::pro_skeleton_bar_shimmer(ui, 34.0, 20.0, 10.0, p_off + 0.05)
        });
    if idx > 0 { row = row.border_t_1().border_color(p.line); }
    row
}

fn render_skel_idp_row(ui: kui_ui::Ui&, idx: i64, narrow: bool, field_w: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let p_off = phase + 0.76 + idx * 0.06;
    var row = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(10.0)
        .pl(16.0)
        .pr(12.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 92.0, 12.0, 4.0, p_off))
                .child(kui::pro_skeleton_bar_shimmer(ui, 136.0, 10.0, 4.0, p_off + 0.02)),
        )
        .child(if narrow {
            kui::pro_skeleton_bar_shimmer(ui, field_w, 32.0, 7.0, p_off + 0.04).w_full()
        } else {
            kui::pro_skeleton_bar_shimmer(ui, field_w, 32.0, 7.0, p_off + 0.04)
        });
    row = if narrow {
        row.flex_col().items_stretch().gap(10.0)
    } else {
        row.flex_row().items_center().justify_between().gap(16.0)
    };
    if idx > 0 { row = row.border_t_1().border_color(p.line); }
    row
}

fn render_loading_skeleton(
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    page_w: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let field_w: f32 = if narrow { 200.0 } else { 240.0 };
    let dom_sub_w: f32 = min(280.0, max(160.0, page_w - 64.0));
    let idp_sub_w: f32 = min(320.0, max(160.0, page_w - 64.0));
    let join_sub_w: f32 = min(236.0, max(140.0, page_w - 110.0));

    var dom_skel = kui_ui::div(ui)
        .w_full()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for idx in 0..2 {
        dom_skel = dom_skel.child(render_skel_dom_row(ui, idx, phase, p));
    }

    var signin_skel = kui_ui::div(ui)
        .w_full()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for idx in 0..3 {
        signin_skel = signin_skel.child(render_skel_signin_row(ui, idx, narrow, phase, p));
    }

    var idp_skel = kui_ui::div(ui)
        .w_full()
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for idx in 0..3 {
        idp_skel = idp_skel.child(render_skel_idp_row(ui, idx, narrow, field_w, phase, p));
    }

    var dom_hdr = kui_ui::div(ui)
        .mt(36.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 106.0, 14.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, dom_sub_w, 12.0, 4.0, phase + 0.04)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 28.0, 6.0, phase + 0.08));
    dom_hdr = if narrow {
        dom_hdr.flex_col().items_start().gap(10.0)
    } else {
        dom_hdr.flex_row().items_end().justify_between().gap(24.0)
    };

    kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .max_w(760.0)
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Security", "安全"))
                .text_size(24.0)
                .line_height(32.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Decide who can sign in to your workspace and how.",
                    "管理谁可以登录你的工作区以及采用何种身份验证方式。",
                ),
            )
            .mt(4.0)
            .text_size(13.0)
            .line_height(20.0)
            .text_color(p.text),
        )
        .child(dom_hdr)
        .child(dom_skel)
        .child(
            kui_ui::div(ui)
                .w_full()
                .mt(8.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .min_h(60.0)
                .py_pad(10.0)
                .pl(16.0)
                .pr(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 12.0, 4.0, phase + 0.28))
                        .child(kui::pro_skeleton_bar_shimmer(ui, join_sub_w, 10.0, 4.0, phase + 0.32)),
                )
                .child(kui::pro_skeleton_bar_shimmer(ui, 34.0, 20.0, 10.0, phase + 0.36)),
        )
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 14.0, 4.0, phase + 0.40)),
        )
        .child(signin_skel)
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 116.0, 14.0, 4.0, phase + 0.68))
                .child(kui::pro_skeleton_bar_shimmer(ui, idp_sub_w, 12.0, 4.0, phase + 0.72)),
        )
        .child(idp_skel)
}

// --- Main Page Renderer ---

fn render_page(s: SettingsSecurityScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;

    let elapsed: f32 = max(0.0, (kui_ui::now_secs() - s.started_at) as f32);
    let scaled = elapsed * 0.75;
    var frac = scaled - (scaled as! i64);
    if frac < 0.0 { frac += 1.0; }
    let phase: f32 = if rm { 0.25 } else { frac };
    if s.loading && !rm {
        ui.request_animation_frame();
    }

    let narrow = page_w < 600.0;
    let pad_x: f32 = if narrow {
        16.0
    } else if page_w < 860.0 {
        24.0
    } else {
        32.0
    };

    let tile_bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
    let input_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let input_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };
    let readonly_surface = frame_bg;
    let readonly_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.12) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let btn_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card };

    let body = if s.loading {
        render_loading_skeleton(ui, base, narrow, page_w, phase, p)
    } else {
        let domain_focused = ui.is_focused(s.domain_ed.id);
        let range_focused = ui.is_focused(s.range_ed.id);
        let range_label_focused = ui.is_focused(s.range_label_ed.id);
        let meta_focused = ui.is_focused(s.meta_ed.id);

        // ── 1. Email domains + Joining ───────────────────────────────────────────────
        let add_domain_head_btn = ss_btn(
            ui,
            key(base, "add-domain-btn"),
            kui::tr(ui, "Add domain", "添加域名"),
            kui::ProBtnStyle.Secondary,
            true,
            kui::ProIcon.Plus,
            p,
        );

        let is_domains_empty = s.values.domains.len == 0 && !s.adding_domain;
        let domains_inner = if is_domains_empty {
            render_empty_block(
                ui,
                kui::ProIcon.Globe,
                kui::tr(ui, "No domains yet", "尚未配置企业域名"),
                kui::tr(
                    ui,
                    "Verify a company domain to unlock joining by domain and single sign-on.",
                    "验证公司邮箱域名即可解锁凭域名自动加入与单点登录。",
                ),
                key(base, "empty-add-domain-btn"),
                kui::tr(ui, "Add domain", "添加域名"),
                frame_bg,
                p,
            )
        } else {
            var dom_card = kui_ui::div(ui)
                .id_u64(key(base, "domains-card"))
                .w_full()
                .mt(12.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col();

            for idx in 0..s.values.domains.len {
                dom_card = dom_card.child(render_domain_row(
                    ui,
                    base,
                    idx,
                    s.values.domains[idx],
                    narrow,
                    s.session_menu_open,
                    tile_bg,
                    p,
                ));
            }

            let add_dom_amt = kui::pro_phase(ui, key(base, "add-domain-fold-phase"), s.adding_domain, 0.24, 0.18);
            if s.adding_domain || add_dom_amt > 0.001 {
                var dom_box = kui_ui::div(ui)
                    .id_u64(key(base, "domain-box"))
                    .h(32.0)
                    .px_pad(10.0)
                    .rounded(7.0)
                    .bg(input_surface)
                    .border_1()
                    .border_color(if domain_focused { p.line_strong } else { input_border })
                    .flex_row()
                    .items_center()
                    .child(kui::input_line(
                        ui,
                        s.domain_ed,
                        "company.com",
                        13.0,
                        30.0,
                        p.ink,
                        p.faint,
                        p.accent_soft,
                    ));
                dom_box = if narrow { dom_box.w_full() } else { dom_box.flex_1().max_w(320.0) };

                var add_dom_row = kui_ui::div(ui)
                    .id_u64(key(base, "add-domain-row"))
                    .w_full()
                    .py_pad(10.0)
                    .pl(if narrow { 14.0 } else { 16.0 })
                    .pr(if narrow { 14.0 } else { 12.0 })
                    .child(dom_box)
                    .child(
                        kui_ui::div(ui)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(ss_btn(
                                ui,
                                if s.adding_domain { key(base, "cancel-add-domain") } else { 0 },
                                kui::tr(ui, "Cancel", "取消"),
                                kui::ProBtnStyle.Secondary,
                                false,
                                kui::ProIcon.Close,
                                p,
                            ))
                            .child(ss_btn(
                                ui,
                                if s.adding_domain { key(base, "submit-add-domain") } else { 0 },
                                kui::tr(ui, "Add", "添加"),
                                kui::ProBtnStyle.Primary,
                                false,
                                kui::ProIcon.Plus,
                                p,
                            )),
                    );
                add_dom_row = if narrow {
                    add_dom_row.flex_col().items_stretch().gap(8.0)
                } else {
                    add_dom_row.flex_row().items_center().justify_between().gap(12.0)
                };
                if s.values.domains.len > 0 {
                    add_dom_row = add_dom_row.border_t_1().border_color(p.line);
                }
                dom_card = dom_card.child(kui::pro_fold(
                    ui,
                    key(base, "add-domain-fold"),
                    add_dom_amt,
                    if narrow { 92.0 } else { 54.0 },
                    add_dom_row,
                ));
            }

            let has_pending = s.values.has_pending_domain();
            let dns_amt = kui::pro_phase(ui, key(base, "dns-txt-fold-phase"), has_pending, 0.24, 0.18);
            if has_pending || dns_amt > 0.001 {
                let dns_copied = s.copied_field == CopiedField.DnsTxt;
                var token_chip = kui_ui::div(ui)
                    .id_u64(key(base, "copy-dns-txt"))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Copy DNS TXT record", "复制 DNS TXT 记录"))
                    .tab_index(0)
                    .px_pad(6.0)
                    .py_pad(1.0)
                    .rounded(5.0)
                    .bg(if dns_copied { p.green_soft } else { p.chip })
                    .hover_bg(if dns_copied { p.green_soft } else { p.chip_hover })
                    .focus_ring(p.focus)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .cursor_pointer()
                    .child(
                        kui_ui::text_el(ui, s.values.dns_verify_token)
                            .font_mono()
                            .text_size(11.5)
                            .text_color(if dns_copied { p.green_ink } else { p.ink })
                            .whitespace_nowrap(),
                    );
                if dns_copied {
                    token_chip = token_chip.child(kui_ui::svg_el(ui, CHECK_SVG, 12.0, 24.0, p.green_ink));
                }

                let dns_hint_row = kui_ui::div(ui)
                    .w_full()
                    .pt(10.0)
                    .pb(12.0)
                    .px_pad(16.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_start()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .mt(2.0)
                            .flex_none()
                            .child(kui_ui::svg_el(ui, INFO_CIRCLE_SVG, 14.0, 24.0, p.faint)),
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_row()
                            .flex_wrap()
                            .items_center()
                            .gap(5.0)
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Add a TXT record", "在域名 DNS 中添加 TXT 记录"))
                                    .text_size(12.5)
                                    .line_height(18.0)
                                    .text_color(p.muted),
                            )
                            .child(token_chip)
                            .child(
                                kui_ui::text_el(
                                    ui,
                                    kui::tr(ui, "to the domain's DNS, then press Verify.", "，完成后点击“验证”。"),
                                )
                                .text_size(12.5)
                                .line_height(18.0)
                                .text_color(p.muted),
                            ),
                    );
                dom_card = dom_card.child(kui::pro_fold(
                    ui,
                    key(base, "dns-txt-fold"),
                    dns_amt,
                    46.0,
                    dns_hint_row,
                ));
            }
            dom_card
        };

        let domains_block = kui::pro_view_transition(
            ui,
            key(base, "domains-block-vtx"),
            if is_domains_empty { 1 } else { 2 },
            domains_inner,
        );

        let has_verified = s.values.has_verified_domain();
        let domain_unlock_alpha = kui::pro_spring_f32(
            ui,
            key(base, "domain-unlock-opacity"),
            if has_verified { 1.0 } else { 0.5 },
            0.24,
        );
        let join_on = s.values.join_by_domain && has_verified;
        let join_sub = if has_verified {
            kui::tr(
                ui,
                "Anyone with a verified address joins as a member without an invite",
                "拥有已验证域名邮箱的成员无需邀请即可自动加入工作区",
            )
        } else {
            kui::tr(
                ui,
                "Verify a domain above to let members join without an invite",
                "请先在上方验证企业域名，以允许成员免邀请自动加入",
            )
        };
        let join_sw, _ = kui::pro_switch_aria(
            ui,
            str(s.id_str, "-join-by-domain-sw"),
            join_on,
            kui::tr(ui, "Join by domain", "凭域名自动加入"),
            34.0,
            20.0,
            false,
        );
        let joining_card = kui_ui::div(ui)
            .id_u64(key(base, "joining-card"))
            .w_full()
            .mt(8.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .min_h(60.0)
            .py_pad(10.0)
            .pl(if narrow { 14.0 } else { 16.0 })
            .pr(if narrow { 14.0 } else { 12.0 })
            .opacity(domain_unlock_alpha)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(24.0)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Join by domain", "凭域名自动加入"))
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(
                        kui_ui::text_el(ui, join_sub)
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted),
                    ),
            )
            .child(join_sw);

        // ── 2. Sign-in card ──────────────────────────────────────────────────────────
        let sso_on = s.values.sso_required && has_verified;
        let tfa_on = s.values.two_factor_required;
        let sso_sub = if has_verified {
            kui::tr(
                ui,
                "Members at a verified domain sign in through your identity provider",
                "已验证域名下的成员必须通过企业身份提供商单点登录",
            )
        } else {
            kui::tr(
                ui,
                "Verify a domain above to require SAML single sign-on",
                "请先在上方验证企业域名，再开启强制 SAML 单点登录",
            )
        };
        let sso_sw, _ = kui::pro_switch_aria(
            ui,
            str(s.id_str, "-sso-required-sw"),
            sso_on,
            kui::tr(ui, "Require single sign-on (SAML)", "强制要求单点登录 (SAML)"),
            34.0,
            20.0,
            false,
        );
        let tfa_sw, _ = kui::pro_switch_aria(
            ui,
            str(s.id_str, "-two-step-sw"),
            tfa_on,
            kui::tr(ui, "Two-step verification", "两步验证"),
            34.0,
            20.0,
            false,
        );

        let sess_trg_eid = key(base, "session-length-select");
        let sess_hov = ui.is_hovered(sess_trg_eid);
        var sess_trigger = kui_ui::div(ui)
            .id_u64(sess_trg_eid)
            .role(kgpui::Role.ComboBox)
            .aria_label(kui::tr(ui, "Session length", "会话有效期"))
            .expanded(s.session_menu_open)
            .tab_index(0)
            .relative()
            .h(32.0)
            .pl(10.0)
            .pr(8.0)
            .rounded(7.0)
            .bg(input_surface)
            .border_1()
            .border_color(if s.session_menu_open || sess_hov { p.line_strong } else { input_border })
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .gap(8.0)
            .cursor_pointer()
            .child(kui::pro_icon(ui, kui::ProIcon.Clock, 16.0, p.muted))
            .child(
                kui_ui::text_el(ui, s.values.session_length.label_tr(ui))
                    .flex_1()
                    .min_w_0()
                    .truncate()
                    .text_size(13.0)
                    .text_color(p.ink)
                    .whitespace_nowrap(),
            )
            .child(kui::pro_icon(
                ui,
                if s.session_menu_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                14.0,
                p.muted,
            ));
        sess_trigger = if narrow { sess_trigger.w_full() } else { sess_trigger.w(160.0).flex_none() };

        var signin_card = kui_ui::div(ui)
            .id_u64(key(base, "signin-card"))
            .w_full()
            .mt(12.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .min_h(60.0)
                    .py_pad(10.0)
                    .pl(if narrow { 14.0 } else { 16.0 })
                    .pr(if narrow { 14.0 } else { 12.0 })
                    .opacity(domain_unlock_alpha)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(24.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(
                                kui_ui::text_el(
                                    ui,
                                    kui::tr(ui, "Require single sign-on (SAML)", "强制要求单点登录 (SAML)"),
                                )
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                            )
                            .child(
                                kui_ui::text_el(ui, sso_sub)
                                    .text_size(12.0)
                                    .line_height(16.0)
                                    .text_color(p.muted),
                            ),
                    )
                    .child(sso_sw),
            )
            .child(
                kui_ui::div(ui)
                    .min_h(60.0)
                    .py_pad(10.0)
                    .pl(if narrow { 14.0 } else { 16.0 })
                    .pr(if narrow { 14.0 } else { 12.0 })
                    .border_t_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(24.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Two-step verification", "两步验证"))
                                    .text_size(13.0)
                                    .line_height(20.0)
                                    .font_medium()
                                    .text_color(p.strong),
                            )
                            .child(
                                kui_ui::text_el(
                                    ui,
                                    kui::tr(
                                        ui,
                                        "Everyone without SSO adds a code from an authenticator app",
                                        "未使用单点登录的成员需输入身份验证器动态验证码",
                                    ),
                                )
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted),
                            ),
                    )
                    .child(tfa_sw),
            );

        let tfa_amt = kui::pro_phase(ui, key(base, "tfa-note-fold-phase"), tfa_on, 0.24, 0.18);
        if tfa_on || tfa_amt > 0.001 {
            let tfa_note_row = kui_ui::div(ui)
                .w_full()
                .py_pad(8.0)
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .border_t_1()
                .border_color(p.line)
                .bg(frame_bg)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Shield, 13.0, p.green_ink))
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "TOTP authenticator codes (6-digit RFC 6238) and recovery keys are enforced on next sign-in.",
                            "下次登录起将强制校验身份验证器 6 位动态口令 (TOTP) 与备用恢复密钥。",
                        ),
                    )
                    .flex_1()
                    .min_w_0()
                    .text_size(12.0)
                    .line_height(16.0)
                    .text_color(p.muted),
                );
            signin_card = signin_card.child(kui::pro_fold(
                ui,
                key(base, "tfa-note-fold"),
                tfa_amt,
                36.0,
                tfa_note_row,
            ));
        }

        var row_session = kui_ui::div(ui)
            .id_u64(key(base, "row-session-length"))
            .min_h(60.0)
            .py_pad(if narrow { 12.0 } else { 10.0 })
            .pl(if narrow { 14.0 } else { 16.0 })
            .pr(if narrow { 14.0 } else { 12.0 })
            .border_t_1()
            .border_color(p.line)
            .child(
                kui_ui::div(ui)
                    .min_w_0()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Session length", "会话有效期"))
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "How long people stay signed in without activity",
                                "成员在无操作状态下保持登录的时长",
                            ),
                        )
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted),
                    ),
            )
            .child(sess_trigger);
        row_session = if narrow {
            row_session.flex_col().items_stretch().gap(10.0)
        } else {
            row_session.flex_row().items_center().justify_between().gap(24.0)
        };
        signin_card = signin_card.child(row_session);

        // ── 3. Identity provider section (smoothly folded when SSO toggles) ─────────
        var idp_holder = kui_ui::div(ui).w_full().flex_col();
        let idp_amt = kui::pro_phase(ui, key(base, "idp-section-fold-phase"), sso_on, 0.24, 0.18);
        if sso_on || idp_amt > 0.001 {
            let aud_copied = s.copied_field == CopiedField.AudienceUri;
            let acs_copied = s.copied_field == CopiedField.AcsUrl;

            var aud_val_box = kui_ui::div(ui)
                .id_u64(key(base, "aud-val-box"))
                .h(32.0)
                .px_pad(10.0)
                .rounded(7.0)
                .bg(readonly_surface)
                .border_1()
                .border_color(readonly_border)
                .flex_row()
                .items_center()
                .overflow_hidden()
                .child(
                    kui_ui::text_el(ui, s.values.audience_uri)
                        .w_full()
                        .truncate()
                        .text_size(13.0)
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                );
            aud_val_box = if narrow { aud_val_box.flex_1().min_w_0() } else { aud_val_box.w(220.0) };

            var aud_ctrl = kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(aud_val_box)
                .child(render_copy_btn(ui, key(base, "copy-audience"), aud_copied, btn_bg, p));
            aud_ctrl = if narrow { aud_ctrl.w_full() } else { aud_ctrl.flex_none() };

            var row_aud = kui_ui::div(ui)
                .id_u64(key(base, "row-audience"))
                .min_h(60.0)
                .py_pad(if narrow { 12.0 } else { 10.0 })
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .child(
                    kui_ui::div(ui)
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, "Audience URI")
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(
                            kui_ui::text_el(ui, "SP entity ID")
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted),
                        ),
                )
                .child(aud_ctrl);
            row_aud = if narrow {
                row_aud.flex_col().items_stretch().gap(10.0)
            } else {
                row_aud.flex_row().items_center().justify_between().gap(24.0)
            };

            var acs_val_box = kui_ui::div(ui)
                .id_u64(key(base, "acs-val-box"))
                .h(32.0)
                .px_pad(10.0)
                .rounded(7.0)
                .bg(readonly_surface)
                .border_1()
                .border_color(readonly_border)
                .flex_row()
                .items_center()
                .overflow_hidden()
                .child(
                    kui_ui::text_el(ui, s.values.acs_url)
                        .w_full()
                        .truncate()
                        .text_size(13.0)
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                );
            acs_val_box = if narrow { acs_val_box.flex_1().min_w_0() } else { acs_val_box.w(220.0) };

            var acs_ctrl = kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(acs_val_box)
                .child(render_copy_btn(ui, key(base, "copy-acs"), acs_copied, btn_bg, p));
            acs_ctrl = if narrow { acs_ctrl.w_full() } else { acs_ctrl.flex_none() };

            var row_acs = kui_ui::div(ui)
                .id_u64(key(base, "row-acs"))
                .min_h(60.0)
                .py_pad(if narrow { 12.0 } else { 10.0 })
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .border_t_1()
                .border_color(p.line)
                .child(
                    kui_ui::div(ui)
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, "ACS URL")
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Assertion consumer service", "断言消费服务地址"))
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted),
                        ),
                )
                .child(acs_ctrl);
            row_acs = if narrow {
                row_acs.flex_col().items_stretch().gap(10.0)
            } else {
                row_acs.flex_row().items_center().justify_between().gap(24.0)
            };

            var meta_box = kui_ui::div(ui)
                .id_u64(key(base, "meta-box"))
                .h(32.0)
                .px_pad(10.0)
                .rounded(7.0)
                .bg(input_surface)
                .border_1()
                .border_color(if meta_focused { p.line_strong } else { input_border })
                .flex_row()
                .items_center()
                .child(kui::input_line(
                    ui,
                    s.meta_ed,
                    "https://idp.example.com/metadata",
                    13.0,
                    30.0,
                    p.ink,
                    p.faint,
                    p.accent_soft,
                ));
            meta_box = if narrow { meta_box.w_full() } else { meta_box.w(260.0).flex_none() };

            var row_meta = kui_ui::div(ui)
                .id_u64(key(base, "row-metadata"))
                .min_h(60.0)
                .py_pad(if narrow { 12.0 } else { 10.0 })
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .border_t_1()
                .border_color(p.line)
                .child(
                    kui_ui::div(ui)
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Metadata URL", "元数据 URL"))
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "From your identity provider", "由企业身份提供商提供"))
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted),
                        ),
                )
                .child(meta_box);
            row_meta = if narrow {
                row_meta.flex_col().items_stretch().gap(10.0)
            } else {
                row_meta.flex_row().items_center().justify_between().gap(24.0)
            };

            let idp_inner = kui_ui::div(ui)
                .w_full()
                .pt(36.0)
                .flex_col()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Identity provider", "身份提供商 (IdP)"))
                        .text_size(14.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong),
                )
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Copy these into Okta, Entra ID or Google Workspace, then paste the metadata URL they give you.",
                            "将以下服务提供商参数填入 Okta、Entra ID 或 Google Workspace，随后粘贴对方提供的元数据 URL。",
                        ),
                    )
                    .mt(2.0)
                    .max_w(620.0)
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(p.muted),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "idp-card"))
                        .w_full()
                        .mt(12.0)
                        .rounded(12.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line)
                        .flex_col()
                        .child(row_aud)
                        .child(row_acs)
                        .child(row_meta),
                );
            idp_holder = idp_holder.child(kui::pro_fold(
                ui,
                key(base, "idp-section-fold"),
                idp_amt,
                if narrow { 360.0 } else { 272.0 },
                idp_inner,
            ));
        }

        // ── 4. IP allowlist section ──────────────────────────────────────────────────
        let add_range_head_btn = ss_btn(
            ui,
            key(base, "add-range-btn"),
            kui::tr(ui, "Add range", "添加网段"),
            kui::ProBtnStyle.Secondary,
            true,
            kui::ProIcon.Plus,
            p,
        );

        let is_ranges_empty = s.values.ip_ranges.len == 0 && !s.adding_range;
        let ranges_inner = if is_ranges_empty {
            render_empty_block(
                ui,
                kui::ProIcon.Shield,
                kui::tr(ui, "No IP ranges", "暂无 IP 白名单"),
                kui::tr(
                    ui,
                    "Every network can reach the workspace until you add a range.",
                    "在添加白名单网段之前，所有网络均可访问该工作区。",
                ),
                key(base, "empty-add-range-btn"),
                kui::tr(ui, "Add range", "添加网段"),
                frame_bg,
                p,
            )
        } else {
            var range_card = kui_ui::div(ui)
                .id_u64(key(base, "ranges-card"))
                .w_full()
                .mt(12.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col();

            for idx in 0..s.values.ip_ranges.len {
                range_card = range_card.child(render_range_row(
                    ui,
                    base,
                    idx,
                    s.values.ip_ranges[idx],
                    narrow,
                    s.session_menu_open,
                    tile_bg,
                    p,
                ));
            }

            let add_rng_amt = kui::pro_phase(ui, key(base, "add-range-fold-phase"), s.adding_range, 0.24, 0.18);
            if s.adding_range || add_rng_amt > 0.001 {
                var rng_box = kui_ui::div(ui)
                    .id_u64(key(base, "range-box"))
                    .h(32.0)
                    .px_pad(10.0)
                    .rounded(7.0)
                    .bg(input_surface)
                    .border_1()
                    .border_color(if range_focused { p.line_strong } else { input_border })
                    .flex_row()
                    .items_center()
                    .child(kui::input_line(
                        ui,
                        s.range_ed,
                        "203.0.113.0/24",
                        13.0,
                        30.0,
                        p.ink,
                        p.faint,
                        p.accent_soft,
                    ));
                rng_box = if narrow { rng_box.w_full() } else { rng_box.flex_1().max_w(220.0) };

                var lbl_box = kui_ui::div(ui)
                    .id_u64(key(base, "range-label-box"))
                    .h(32.0)
                    .px_pad(10.0)
                    .rounded(7.0)
                    .bg(input_surface)
                    .border_1()
                    .border_color(if range_label_focused { p.line_strong } else { input_border })
                    .flex_row()
                    .items_center()
                    .child(kui::input_line(
                        ui,
                        s.range_label_ed,
                        kui::tr(ui, "Label (optional)", "备注（可选）"),
                        13.0,
                        30.0,
                        p.ink,
                        p.faint,
                        p.accent_soft,
                    ));
                lbl_box = if narrow { lbl_box.w_full() } else { lbl_box.flex_1().max_w(180.0) };

                var inputs_grp = kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .gap(8.0)
                    .child(rng_box)
                    .child(lbl_box);
                inputs_grp = if narrow {
                    inputs_grp.flex_col().items_stretch()
                } else {
                    inputs_grp.flex_row().items_center()
                };

                var add_range_row = kui_ui::div(ui)
                    .id_u64(key(base, "add-range-row"))
                    .w_full()
                    .py_pad(10.0)
                    .pl(if narrow { 14.0 } else { 16.0 })
                    .pr(if narrow { 14.0 } else { 12.0 })
                    .child(inputs_grp)
                    .child(
                        kui_ui::div(ui)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(ss_btn(
                                ui,
                                if s.adding_range { key(base, "cancel-add-range") } else { 0 },
                                kui::tr(ui, "Cancel", "取消"),
                                kui::ProBtnStyle.Secondary,
                                false,
                                kui::ProIcon.Close,
                                p,
                            ))
                            .child(ss_btn(
                                ui,
                                if s.adding_range { key(base, "submit-add-range") } else { 0 },
                                kui::tr(ui, "Add", "添加"),
                                kui::ProBtnStyle.Primary,
                                false,
                                kui::ProIcon.Plus,
                                p,
                            )),
                    );
                add_range_row = if narrow {
                    add_range_row.flex_col().items_stretch().gap(8.0)
                } else {
                    add_range_row.flex_row().items_center().justify_between().gap(12.0)
                };
                if s.values.ip_ranges.len > 0 {
                    add_range_row = add_range_row.border_t_1().border_color(p.line);
                }
                range_card = range_card.child(kui::pro_fold(
                    ui,
                    key(base, "add-range-fold"),
                    add_rng_amt,
                    if narrow { 132.0 } else { 54.0 },
                    add_range_row,
                ));
            }
            range_card
        };

        let ranges_block = kui::pro_view_transition(
            ui,
            key(base, "ranges-block-vtx"),
            if is_ranges_empty { 1 } else { 2 },
            ranges_inner,
        );

        // ── 5. Danger zone section ───────────────────────────────────────────────────
        var sign_out_trigger = kui_ui::div(ui)
            .id_u64(key(base, "sign-out-everyone-btn"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Sign out everyone", "强制退出所有人"))
            .tab_index(0)
            .h(30.0)
            .pl(12.0)
            .pr(10.0)
            .rounded(8.0)
            .border_1()
            .border_color(p.red.opacity(0.35))
            .hover_bg(p.red.opacity(0.08))
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .gap(6.0)
            .cursor_pointer()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Sign out everyone", "退出全部成员"))
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.red)
                    .whitespace_nowrap(),
            )
            .child(kui_ui::svg_el(ui, SIGN_OUT_SVG, 15.0, 24.0, p.red));
        sign_out_trigger = if narrow { sign_out_trigger.w_full() } else { sign_out_trigger.flex_none() };

        var danger_row = kui_ui::div(ui)
            .id_u64(key(base, "row-danger"))
            .min_h(60.0)
            .py_pad(if narrow { 12.0 } else { 10.0 })
            .pl(if narrow { 14.0 } else { 16.0 })
            .pr(if narrow { 14.0 } else { 12.0 })
            .child(
                kui_ui::div(ui)
                    .min_w_0()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Sign out everyone", "退出全部成员"))
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "Ends every session in the workspace, yours included. People sign in again.",
                                "立即终止工作区内的全部会话（含你自己），所有成员需重新登录。",
                            ),
                        )
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted),
                    ),
            )
            .child(sign_out_trigger);
        danger_row = if narrow {
            danger_row.flex_col().items_stretch().gap(10.0)
        } else {
            danger_row.flex_row().items_center().justify_between().gap(24.0)
        };

        var danger_card = kui_ui::div(ui)
            .id_u64(key(base, "danger-card"))
            .w_full()
            .mt(12.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .child(danger_row);

        let so_amt = kui::pro_phase(ui, key(base, "sign-out-all-fold-phase"), s.sign_out_confirm_open, 0.24, 0.18);
        if s.sign_out_confirm_open || so_amt > 0.001 {
            let confirm_solid = kui_ui::div(ui)
                .id_u64(if s.sign_out_confirm_open { key(base, "confirm-sign-out-all-btn") } else { 0 })
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Confirm sign out everyone", "确认退出全部成员"))
                .tab_index(if s.sign_out_confirm_open { 0 } else { -1 })
                .h(28.0)
                .px_pad(12.0)
                .rounded(7.0)
                .bg(p.red)
                .hover_bg(p.red.opacity(0.88))
                .focus_ring(p.focus)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Sign out now", "确认退出"))
                        .text_size(12.5)
                        .font_medium()
                        .text_color(kui_ui::rgb(0xffffff))
                        .whitespace_nowrap(),
                );

            var sign_out_confirm_row = kui_ui::div(ui)
                .w_full()
                .pt(12.0)
                .pb(14.0)
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .border_t_1()
                .border_color(p.line)
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Sign everyone out of this workspace right now? Running agents finish, and everyone signs in again.",
                            "确定立即退出工作区内所有成员吗？运行中的智能体将继续完成，所有浏览器与客户端需重新登录。",
                        ),
                    )
                    .flex_1()
                    .min_w_0()
                    .text_size(12.5)
                    .line_height(18.0)
                    .text_color(p.ink),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(ss_btn(
                            ui,
                            if s.sign_out_confirm_open { key(base, "cancel-sign-out-all-btn") } else { 0 },
                            kui::tr(ui, "Cancel", "取消"),
                            kui::ProBtnStyle.Secondary,
                            false,
                            kui::ProIcon.Close,
                            p,
                        ))
                        .child(confirm_solid),
                );
            sign_out_confirm_row = if narrow {
                sign_out_confirm_row.flex_col().items_stretch().gap(10.0)
            } else {
                sign_out_confirm_row.flex_row().items_center().justify_between().gap(16.0)
            };

            danger_card = danger_card.child(kui::pro_fold(
                ui,
                key(base, "sign-out-all-fold"),
                so_amt,
                if narrow { 108.0 } else { 64.0 },
                sign_out_confirm_row,
            ));
        }

        // ── Posture Summary Bar ──────────────────────────────────────────────────────
        let score = s.values.posture_score();
        let posture_ratio: f32 = score / 4.0;
        let posture_fill = if score >= 3 { p.green_ink } else { p.ink.opacity(0.65) };

        let posture_bar = kui_ui::div(ui)
            .id_u64(key(base, "posture-bar"))
            .w_full()
            .mt(16.0)
            .py_pad(10.0)
            .px_pad(14.0)
            .rounded(10.0)
            .bg(frame_bg)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(16.0)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(kui::pro_icon(
                        ui,
                        kui::ProIcon.Shield,
                        14.0,
                        if score >= 3 { p.green_ink } else { p.muted },
                    ))
                    .child(
                        kui_ui::text_el(
                            ui,
                            str(
                                kui::tr(ui, "Workspace security posture", "工作区安全防护等级"),
                                ": ",
                                score,
                                "/4",
                            ),
                        )
                        .truncate()
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "posture-track"))
                    .w(if narrow { 84.0 } else { 128.0 })
                    .flex_none()
                    .child(kui::pro_spring_bar_keyed(
                        ui,
                        key(base, "security-posture-bar"),
                        posture_ratio,
                        posture_fill,
                        p.chip,
                        4.0,
                        2.0,
                    )),
            );

        // ── Section Headers (responsive desktop vs narrow stacking) ──────────────────
        var domains_hdr = kui_ui::div(ui)
            .id_u64(key(base, "domains-header"))
            .w_full()
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Email domains", "企业邮箱域名"))
                            .text_size(14.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "Verify the domains your team signs in with. Verified domains unlock joining by domain and single sign-on.",
                                "验证团队成员登录所用的企业邮箱域名。验证通过后即可开启凭域名自动加入与单点登录。",
                            ),
                        )
                        .mt(2.0)
                        .max_w(620.0)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.muted),
                    ),
            )
            .child(add_domain_head_btn);
        domains_hdr = if narrow {
            domains_hdr.flex_col().items_start().gap(10.0)
        } else {
            domains_hdr.flex_row().items_end().justify_between().gap(24.0)
        };

        var ranges_hdr = kui_ui::div(ui)
            .id_u64(key(base, "ranges-header"))
            .w_full()
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w_0()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "IP allowlist", "IP 白名单"))
                            .text_size(14.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "Only let people in from these ranges. With none, every network can reach the workspace.",
                                "仅允许来自指定网段的访问。未设置时，所有网络均可连接工作区。",
                            ),
                        )
                        .mt(2.0)
                        .max_w(620.0)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.muted),
                    ),
            )
            .child(add_range_head_btn);
        ranges_hdr = if narrow {
            ranges_hdr.flex_col().items_start().gap(10.0)
        } else {
            ranges_hdr.flex_row().items_end().justify_between().gap(24.0)
        };

        kui_ui::div(ui)
            .w_full()
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Security", "安全"))
                    .text_size(24.0)
                    .line_height(32.0)
                    .font_medium()
                    .text_color(p.strong),
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Decide who can sign in to your workspace and how.",
                        "管理谁可以登录你的工作区以及采用何种身份验证方式。",
                    ),
                )
                .mt(4.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.text),
            )
            .child(posture_bar)
            // Email domains + Joining
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(36.0)
                    .flex_col()
                    .child(domains_hdr)
                    .child(domains_block)
                    .child(joining_card),
            )
            // Sign-in
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(36.0)
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Sign-in", "登录策略"))
                            .text_size(14.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(signin_card),
            )
            // Identity provider
            .child(idp_holder)
            // IP allowlist
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(36.0)
                    .flex_col()
                    .child(ranges_hdr)
                    .child(ranges_block),
            )
            // Danger zone
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(36.0)
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Danger zone", "危险操作"))
                            .text_size(14.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(danger_card),
            )
    };

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page-root"))
        .relative()
        .size_full()
        .min_h_0()
        .bg(p.panel)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "scroll"))
                .size_full()
                .min_h_0()
                .overflow_y_scroll()
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_none()
                        .pt(46.0)
                        .pb(56.0)
                        .px_pad(pad_x)
                        .flex_col()
                        .items_center()
                        .child(
                            kui::pro_view_transition(
                                ui,
                                key(base, "security-body-vtx"),
                                if s.loading { 1 } else { 2 },
                                body,
                            )
                            .w_full()
                            .max_w(760.0)
                            .flex_none(),
                        ),
                ),
        );

    // Anchored floating Session length popover (scrim before popover so popover sits on top)
    let menu_open = !s.loading && s.session_menu_open;
    let pop_amt = kui::pro_phase(ui, key(base, "session-popover-pres"), menu_open, 0.18, 0.14);
    if !s.loading && (menu_open || pop_amt > 0.005) {
        if menu_open {
            page = page.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "session-scrim"))
                    .absolute()
                    .overlay()
                    .z_index(20)
                    .inset_0(),
            );
        }
        page = page.child(render_session_dropdown(s, ui, base, menu_open, pop_amt, p));
    }

    // Bottom-right auto-dismissing timed toast (2.60s + hover pause)
    if s.toast_msg.len > 0 {
        page = page.child(
            kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28),
        );
    }

    page
}

// --- Top-Level Screen Render (Full AppShell Settings Preset + Standalone Mode) ---

fn render(s: SettingsSecurityScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    let fallback_w: f32 = if s.standalone {
        ui.viewport_w
    } else {
        let side_w = s.shell.page_sidebar_width(ui, shell_base);
        let inset: f32 = if side_w == 0.0 { 16.0 } else { 8.0 };
        max(1.0, ui.viewport_w - side_w - inset - 2.0)
    };
    let measured = ui.bounds_of(key(base, "page-root")).size.width;
    let vp_changed = abs(ui.viewport_w - s.last_vp_w) > 0.5;
    s.last_vp_w = ui.viewport_w;
    if s.standalone && measured <= 1.0 {
        ui.request_animation_frame();
    }
    let page_w = if measured > 1.0 && !vp_changed { measured } else { fallback_w };
    s.page_width = page_w;

    let page = s.render_page(ui, base, page_w);
    if s.standalone {
        return page;
    }

    // Exact Settings sidebar groups & icons matching settings_security.rs:328-362:
    // Personal (Profile, Preferences, Notifications, Privacy) + Workspace (General, Members, Models, Security active, Billing)
    let items: kui::ShellNavItem[9] = [
        kui::ShellNavItem { id: "profile", label: kui::tr(ui, "Profile", "个人资料"), icon: kui::ProIcon.User },
        kui::ShellNavItem { id: "preferences", label: kui::tr(ui, "Preferences", "偏好设置"), icon: kui::ProIcon.Sliders },
        kui::ShellNavItem { id: "notifications", label: kui::tr(ui, "Notifications", "通知"), icon: kui::ProIcon.Bell },
        kui::ShellNavItem { id: "privacy", label: kui::tr(ui, "Privacy", "隐私"), icon: kui::ProIcon.Shield },
        kui::ShellNavItem { id: "general", label: kui::tr(ui, "General", "常规"), icon: kui::ProIcon.Settings },
        kui::ShellNavItem { id: "members", label: kui::tr(ui, "Members", "成员与团队"), icon: kui::ProIcon.Users },
        kui::ShellNavItem { id: "models", label: kui::tr(ui, "Models", "模型"), icon: kui::ProIcon.Building },
        kui::ShellNavItem { id: "security", label: kui::tr(ui, "Security", "安全"), icon: kui::ProIcon.KeyLock },
        kui::ShellNavItem { id: "billing", label: kui::tr(ui, "Billing", "账单与订阅"), icon: kui::ProIcon.CreditCard },
    ];
    let groups: kui::ShellNavGroup[2] = [
        kui::ShellNavGroup { heading: kui::tr(ui, "Personal", "个人"), start_idx: 0, count: 4 },
        kui::ShellNavGroup { heading: kui::tr(ui, "Workspace", "工作区"), start_idx: 4, count: 5 },
    ];

    let ws_str: const u8[:] = if s.workspace.len > 0 { s.workspace } else { "Acme" };
    let uname_str: const u8[:] = if s.user.name.len > 0 { s.user.name } else { "Alex Morgan" };
    let uemail_str: const u8[:] = if s.user.email.len > 0 { s.user.email } else { "alex@acme.com" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        uname_str,
        uemail_str,
        items,
        groups,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        s.emit(SettingsSecurityEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    } else if s.shell.last_event == kui::AppShellEvent.Back {
        s.emit(SettingsSecurityEvent.Navigate { label: buf64("Back to app") });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: SettingsSecurityScreen[16] = [SettingsSecurityScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("settings-security:preview") {
        init_screen(s, "settings-security");
    }
    s.render(ui)
}
