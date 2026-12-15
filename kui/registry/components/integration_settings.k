// IntegrationSettings — Connected SaaS integration settings card with API key masking,
// live domain validation, searchable timezone popover, and animated Discard / Save changes footer.
// 1:1 source-level, layout, motion, and interaction pure-K port of upstream KUI:
//   - registry/src/components/integration_settings.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_integration_settings;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.clipboard;
import primitives.editor;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

const MAX_TIME_ZONES: i64 = 32;
const MAX_EVENTS: i64 = 16;

let SHOPIFY_BAG_SVG: const u8[:] = "<path d=\"M9.1 7.2V6.3C9.1 4.65 10.4 3.3 12.0 3.3C13.6 3.3 14.9 4.65 14.9 6.3V7.2\" stroke=\"#95BF47\" stroke-width=\"1.85\" stroke-linecap=\"round\" fill=\"none\"/><path d=\"M5.6 7.2L16.3 6.3L18.4 20.1L4.4 18.9L5.6 7.2Z\" fill=\"#95BF47\"/><path d=\"M16.3 6.3L19.6 7.4L18.4 20.1L16.3 6.3Z\" fill=\"#5E8E3E\"/><path d=\"M12.9 10.6C12.3 10.1 11.4 9.9 10.6 10.2C9.7 10.5 9.3 11.3 9.6 12.0C9.9 12.7 10.9 12.9 11.8 13.3C12.8 13.7 13.1 14.6 12.7 15.5C12.2 16.4 10.9 16.8 9.6 16.2C9.1 16.0 8.7 15.6 8.4 15.2\" stroke=\"#FFFFFF\" stroke-width=\"1.65\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";

let PREVIEW_DEMO_KEYS: (const u8[:])[16] = [
    "demo:integration_settings:slot0",  "demo:integration_settings:slot1",
    "demo:integration_settings:slot2",  "demo:integration_settings:slot3",
    "demo:integration_settings:slot4",  "demo:integration_settings:slot5",
    "demo:integration_settings:slot6",  "demo:integration_settings:slot7",
    "demo:integration_settings:slot8",  "demo:integration_settings:slot9",
    "demo:integration_settings:slot10", "demo:integration_settings:slot11",
    "demo:integration_settings:slot12", "demo:integration_settings:slot13",
    "demo:integration_settings:slot14", "demo:integration_settings:slot15",
];

// --- Deterministic ElementId Helpers ---

fn eid_key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn card_eid(base: u64) -> u64 { eid_key(base, "card") }
fn provider_tile_eid(base: u64) -> u64 { eid_key(base, "provider-tile") }
fn count_badge_eid(base: u64) -> u64 { eid_key(base, "count-badge") }
fn hdr_meta_eid(base: u64) -> u64 { eid_key(base, "hdr-meta") }
fn switch_id_str(sid: const u8[:]) -> u8[..96] { buf96(str(sid, ":master-switch")) }
fn master_switch_eid(sid: const u8[:]) -> u64 { kui_ui::eid_hash(switch_id_str(sid)) }
fn key_section_eid(base: u64) -> u64 { eid_key(base, "key-section") }
fn key_bar_eid(base: u64) -> u64 { eid_key(base, "key-bar") }
fn key_reveal_eid(base: u64) -> u64 { eid_key(base, "key-reveal") }
fn key_copy_eid(base: u64) -> u64 { eid_key(base, "key-copy") }
fn key_copy_chk_eid(base: u64) -> u64 { eid_key(base, "key-copy-chk") }
fn key_copy_lbl_eid(base: u64) -> u64 { eid_key(base, "key-copy-lbl") }
fn key_regen_eid(base: u64) -> u64 { eid_key(base, "key-regen") }
fn key_regen_chk_eid(base: u64) -> u64 { eid_key(base, "key-regen-chk") }
fn key_regen_lbl_eid(base: u64) -> u64 { eid_key(base, "key-regen-lbl") }
fn new_key_fold_phase_eid(base: u64) -> u64 { eid_key(base, "new-key-fold-phase") }
fn new_key_fold_eid(base: u64) -> u64 { eid_key(base, "new-key-fold") }
fn url_section_eid(base: u64) -> u64 { eid_key(base, "url-section") }
fn url_status_eid(base: u64) -> u64 { eid_key(base, "url-status") }
fn url_bar_eid(base: u64) -> u64 { eid_key(base, "url-bar") }
fn url_trail_icon_eid(base: u64) -> u64 { eid_key(base, "url-trail-icon") }
fn tz_section_eid(base: u64) -> u64 { eid_key(base, "tz-section") }
fn tz_btn_eid(base: u64) -> u64 { eid_key(base, "tz-btn") }
fn tz_cur_lbl_eid(base: u64) -> u64 { eid_key(base, "tz-cur-lbl") }
fn tz_pres_eid(base: u64) -> u64 { eid_key(base, "tz-pres") }
fn tz_pop_eid(base: u64) -> u64 { eid_key(base, "tz-pop") }
fn tz_scroll_eid(base: u64) -> u64 { eid_key(base, "tz-scroll") }
fn tz_opt_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("tz-opt-", idx)) }
fn tz_chk_eid(base: u64, idx: i64) -> u64 { eid_key(base, str("tz-chk-", idx)) }
fn settings_fold_phase_eid(base: u64) -> u64 { eid_key(base, "settings-fold-phase") }
fn settings_fold_eid(base: u64) -> u64 { eid_key(base, "settings-fold") }
fn dirty_pres_eid(base: u64) -> u64 { eid_key(base, "dirty-pres") }
fn dirty_bar_eid(base: u64) -> u64 { eid_key(base, "dirty-bar") }
fn discard_btn_eid(base: u64) -> u64 { eid_key(base, "dirty-discard") }
fn save_btn_eid(base: u64) -> u64 { eid_key(base, "dirty-save") }
fn empty_connect_eid(base: u64) -> u64 { eid_key(base, "empty-connect") }
fn skel_header_eid(base: u64) -> u64 { eid_key(base, "skel-header") }
fn skel_avatar_eid(base: u64) -> u64 { eid_key(base, "skel-avatar") }
fn toast_eid(base: u64) -> u64 { eid_key(base, "toast") }

// --- UTF-8 Buffer & String Helpers ---

fn utf8_clip(src: const u8[:], cap: i64) -> i64 {
    var n = min(src.len, cap);
    while n > 0 && n < src.len && (src[n] & 0xc0) == 0x80 {
        n -= 1;
    }
    n
}

fn buf48(src: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(src, 48);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf64(src: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(src, 64);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf96(src: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(src, 96);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn buf128(src: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(src, 128);
    if n > 0 { out.append(src[0..n]); }
    out
}

fn bytes_eq(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if lhs[idx] != rhs[idx] { return false; }
        idx += 1;
    }
    true
}

fn ascii_lower(ch: u8) -> u8 {
    if ch >= 'A' && ch <= 'Z' { ch + 32 } else { ch }
}

fn eq_ignore_ascii_case(lhs: const u8[:], rhs: const u8[:]) -> bool {
    if lhs.len != rhs.len { return false; }
    var idx: i64 = 0;
    while idx < lhs.len {
        if ascii_lower(lhs[idx]) != ascii_lower(rhs[idx]) { return false; }
        idx += 1;
    }
    true
}

fn is_ascii_ws(ch: u8) -> bool {
    ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n'
}

fn trim_ws(src: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < src.len && is_ascii_ws(src[lo]) { lo += 1; }
    var hi: i64 = src.len;
    while hi > lo && is_ascii_ws(src[hi - 1]) { hi -= 1; }
    src[lo..hi]
}

fn starts_with(src: const u8[:], prefix: const u8[:]) -> bool {
    if src.len < prefix.len { return false; }
    bytes_eq(src[0..prefix.len], prefix)
}

fn strip_url_scheme(raw: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while raw.len - lo >= 8 && bytes_eq(raw[lo..(lo + 8)], "https://") {
        lo += 8;
    }
    while raw.len - lo >= 7 && bytes_eq(raw[lo..(lo + 7)], "http://") {
        lo += 7;
    }
    raw[lo..raw.len]
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    let trimmed = trim_ws(needle);
    if trimmed.len == 0 { return true; }
    if trimmed.len > hay.len { return false; }
    let lim = hay.len - trimmed.len + 1;
    var i: i64 = 0;
    while i < lim {
        var ok = true;
        var j: i64 = 0;
        while j < trimmed.len {
            if ascii_lower(hay[i + j]) != ascii_lower(trimmed[j]) {
                ok = false;
                break;
            }
            j += 1;
        }
        if ok { return true; }
        i += 1;
    }
    false
}

fn is_ascii_alpha(ch: u8) -> bool {
    (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z')
}

fn is_ascii_alnum(ch: u8) -> bool {
    is_ascii_alpha(ch) || (ch >= '0' && ch <= '9')
}

// --- Public Domain Validation & Types (1:1 Rust Parity) ---

// Validate a bare host/domain or path (`"lumen-studio.com"`, `"api.kense.dev/v1"`).
fn is_valid_site_address(raw: const u8[:]) -> bool {
    let stripped = strip_url_scheme(trim_ws(raw));
    var hi = stripped.len;
    while hi > 0 && stripped[hi - 1] == '/' { hi -= 1; }
    if hi == 0 { return false; }

    var host_end = hi;
    var idx: i64 = 0;
    while idx < hi {
        if stripped[idx] == ' ' { return false; }
        if stripped[idx] == '/' && host_end == hi { host_end = idx; }
        idx += 1;
    }
    if host_end < 4 { return false; }
    if stripped[0] == '.' || stripped[host_end - 1] == '.' { return false; }

    var label_count: i64 = 0;
    var lbl_start: i64 = 0;
    var last_lbl_start: i64 = 0;
    var last_lbl_end: i64 = 0;
    var pos: i64 = 0;
    while pos <= host_end {
        if pos == host_end || stripped[pos] == '.' {
            let lbl_len = pos - lbl_start;
            if lbl_len == 0 { return false; }
            if stripped[lbl_start] == '-' || stripped[pos - 1] == '-' { return false; }
            var k = lbl_start;
            while k < pos {
                if !is_ascii_alnum(stripped[k]) && stripped[k] != '-' { return false; }
                k += 1;
            }
            label_count += 1;
            last_lbl_start = lbl_start;
            last_lbl_end = pos;
            lbl_start = pos + 1;
        }
        pos += 1;
    }
    if label_count < 2 { return false; }
    let tld_len = last_lbl_end - last_lbl_start;
    if tld_len < 2 { return false; }
    var ti = last_lbl_start;
    while ti < last_lbl_end {
        if !is_ascii_alpha(stripped[ti]) { return false; }
        ti += 1;
    }
    true
}

// Editable values managed inside `IntegrationSettings`.
struct IntegrationValues {
    enabled: bool = true,
    api_key: u8[..128] = [],
    site_url: u8[..128] = [],
    time_zone: u8[..96] = [],
}

fn integration_values_default() -> IntegrationValues {
    IntegrationValues {
        enabled: true,
        api_key: buf128("sk_demo_9f8a4c2d1e7b6035a9c4e210"),
        site_url: buf128("lumen-studio.com"),
        time_zone: buf96("(GMT +01:00) Berlin"),
    }
}

fn integration_values_new(
    enabled: bool,
    api_key: const u8[:],
    site_url: const u8[:],
    time_zone: const u8[:],
) -> IntegrationValues {
    IntegrationValues {
        enabled: enabled,
        api_key: buf128(api_key),
        site_url: buf128(site_url),
        time_zone: buf96(time_zone),
    }
}

fn integration_values_eq(lhs: const IntegrationValues&, rhs: const IntegrationValues&) -> bool {
    lhs.enabled == rhs.enabled
        && bytes_eq(lhs.api_key, rhs.api_key)
        && bytes_eq(lhs.site_url, rhs.site_url)
        && bytes_eq(lhs.time_zone, rhs.time_zone)
}

// Typed events with payloads emitted by `IntegrationSettings`.
enum IntegrationSettingsEvent {
    Toggled { enabled: bool },
    KeyGenerated { key: u8[..128] },
    KeyCopied { key: u8[..128] },
    Saved { values: IntegrationValues },
    Discarded { values: IntegrationValues },
}

fn default_time_zones() -> u8[..96][..32] {
    var out: u8[..96][..32] = [];
    out.push(buf96("(GMT +00:00) UTC"));
    out.push(buf96("(GMT +00:00) London"));
    out.push(buf96("(GMT +01:00) Berlin"));
    out.push(buf96("(GMT -05:00) New York"));
    out.push(buf96("(GMT -08:00) San Francisco"));
    out.push(buf96("(GMT +08:00) Shanghai"));
    out.push(buf96("(GMT +08:00) Singapore"));
    out.push(buf96("(GMT +09:00) Tokyo"));
    out.push(buf96("(GMT +10:00) Sydney"));
    out
}

fn push_hex_u64(dst: u8[..128]&, val: u64, digits: i64) {
    let hex_chars: const u8[:] = "0123456789abcdef";
    var shift = (digits - 1) * 4;
    while shift >= 0 {
        let nib = ((val >> (shift as u64)) & 15) as i64;
        dst.push(hex_chars[nib]);
        shift -= 4;
    }
}

// Match Rust `format!("sk_live_{stamp:016x}{:08x}", gen_seq * 7919)` bit-for-bit.
fn format_generated_key(seq: u32) -> u8[..128] {
    var out: u8[..128] = [];
    out.append("sk_live_");
    let stamp: u64 = (seq as u64) * 0x9E3779B97F4A7C15;
    let tail: u64 = ((seq * 7919) as u64) & 0xFFFFFFFF;
    push_hex_u64(out, stamp, 16);
    push_hex_u64(out, tail, 8);
    out
}

// --- Main IntegrationSettings State Struct ---

struct IntegrationSettings {
    initialized: bool = false,
    id_buf: u8[..64] = [],
    provider: u8[..64] = [],
    name: u8[..96] = [],
    name_zh: u8[..96] = [],
    has_count: bool = true,
    count: i64 = 128,
    meta: u8[..128] = [],
    meta_zh: u8[..128] = [],
    site_hint: u8[..128] = [],
    site_hint_zh: u8[..128] = [],
    time_zones_list: u8[..96][..32] = [],
    saved: IntegrationValues = IntegrationValues {},
    draft: IntegrationValues = IntegrationValues {},
    key_revealed: bool = false,
    key_just_generated: bool = false,
    copied_at: f64 = -10.0,
    regenerated_at: f64 = -10.0,
    gen_seq: u32 = 1,
    tz_open: bool = false,
    tz_query: u8[..96] = [],
    key_editor: kui::Editor = kui::Editor { .. },
    url_editor: kui::Editor = kui::Editor { .. },
    tz_search_editor: kui::Editor = kui::Editor { .. },
    last_focused_ed: u64 = 0,
    loading: bool = false,
    empty: bool = false,
    measured_width: f32 = 560.0,
    last_vp_w: f32 = 0.0,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    event_log: IntegrationSettingsEvent[..16] = [],
}

fn id_str(s: const IntegrationSettings&) -> const u8[:] {
    if s.id_buf.len > 0 { return s.id_buf; }
    "integration-settings"
}

fn push_event(s: IntegrationSettings&, ev: IntegrationSettingsEvent) {
    if s.event_log.len >= MAX_EVENTS {
        var idx: i64 = 0;
        while idx + 1 < s.event_log.len {
            s.event_log[idx] = s.event_log[idx + 1];
            idx += 1;
        }
        s.event_log.resize(MAX_EVENTS - 1);
    }
    s.event_log.push(ev);
}

fn set_toast(s: IntegrationSettings&, msg: const u8[:]) {
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer { started: kui_ui::now_secs(), paused: 0.0, hover_start: -1.0 };
}

fn init_integration_settings(s: IntegrationSettings&, id: const u8[:]) {
    let clean_id = if id.len > 0 { id } else { "integration-settings" };
    let defaults = integration_values_default();
    s.initialized = true;
    s.id_buf = buf64(clean_id);
    s.provider = buf64("shopify");
    s.name = buf96("Shopify store");
    s.name_zh = buf96("Shopify 店铺同步");
    s.has_count = true;
    s.count = 128;
    s.meta = buf128("Connected on March 4, 2026 at 09:12");
    s.meta_zh = buf128("已于 2026年3月4日 09:12 连接");
    s.site_hint = buf128("Your store's primary domain from Settings › Domains");
    s.site_hint_zh = buf128("请填写设置 › 域名管理中的主站点域名");
    s.time_zones_list = default_time_zones();
    s.saved = defaults;
    s.draft = defaults;
    s.key_revealed = false;
    s.key_just_generated = false;
    s.copied_at = -10.0;
    s.regenerated_at = -10.0;
    s.gen_seq = 1;
    s.tz_open = false;
    s.tz_query.resize(0);
    s.key_editor = kui::editor_new(str(clean_id, "-key-ed"), kui::InputMode.Password, "sk_live_...");
    s.key_editor.masked = true;
    s.key_editor.set_text(s.draft.api_key);
    s.url_editor = kui::editor_new(str(clean_id, "-url-ed"), kui::InputMode.Single, "yourstore.com");
    s.url_editor.set_text(s.draft.site_url);
    s.tz_search_editor = kui::editor_new(str(clean_id, "-tz-search-ed"), kui::InputMode.Search, "Search time zones...");
    s.last_focused_ed = 0;
    s.loading = false;
    s.empty = false;
    s.measured_width = 560.0;
    s.last_vp_w = 0.0;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.event_log.resize(0);
}

// --- Public Constructor & ALL 9 Builders (1:1 Rust Parity) ---

fn new(id: const u8[:]) -> IntegrationSettings {
    var s = IntegrationSettings {};
    init_integration_settings(s, id);
    s
}

// Set the provider icon identifier rendered via `pro_app_tile` (e.g. `"stripe"`, `"slack"`, `"github"`, `"hubspot"`).
fn with_provider(s: IntegrationSettings, provider: const u8[:]) -> IntegrationSettings {
    var out = s;
    out.provider = buf64(provider);
    out
}

// Set the connected integration display name.
fn with_name(s: IntegrationSettings, name: const u8[:]) -> IntegrationSettings {
    var out = s;
    out.name = buf96(name);
    out.name_zh = buf96(name);
    out
}

// Set or clear the numeric item badge beside the integration name (pass `has_count = false` or negative `count` to clear).
fn with_count(s: IntegrationSettings, count: i64, has_count: bool = true) -> IntegrationSettings {
    var out = s;
    if !has_count || count < 0 {
        out.has_count = false;
        out.count = 0;
    } else {
        out.has_count = true;
        out.count = count;
    }
    out
}

// Customize the connection status subtitle shown when enabled.
fn with_meta(s: IntegrationSettings, meta: const u8[:]) -> IntegrationSettings {
    var out = s;
    out.meta = buf128(meta);
    out.meta_zh = buf128(meta);
    out
}

// Customize the helper text beneath the site address input.
fn with_site_hint(s: IntegrationSettings, hint: const u8[:]) -> IntegrationSettings {
    var out = s;
    out.site_hint = buf128(hint);
    out.site_hint_zh = buf128(hint);
    out
}

// Configure initial saved & draft `IntegrationValues`.
fn with_values(s: IntegrationSettings, values: IntegrationValues) -> IntegrationSettings {
    var out = s;
    out.saved = values;
    out.draft = values;
    out.key_editor.set_text(out.draft.api_key);
    out.url_editor.set_text(out.draft.site_url);
    out
}

// Override the selectable timezone list.
fn with_time_zones(s: IntegrationSettings, zones: const (const u8[:])[:]) -> IntegrationSettings {
    var out = s;
    out.time_zones_list.resize(0);
    let lim = min(zones.len, MAX_TIME_ZONES);
    var idx: i64 = 0;
    while idx < lim {
        out.time_zones_list.push(buf96(zones[idx]));
        idx += 1;
    }
    out
}

// Toggle skeleton loading state.
fn with_loading(s: IntegrationSettings, loading: bool) -> IntegrationSettings {
    var out = s;
    out.loading = loading;
    out
}

// Toggle empty state.
fn with_empty(s: IntegrationSettings, empty: bool) -> IntegrationSettings {
    var out = s;
    out.empty = empty;
    out
}

// --- Public Domain Methods (ALL 13 Rust Methods + Event Log Accessors) ---

// Return last committed `IntegrationValues`.
fn saved_values(s: const IntegrationSettings&) -> IntegrationValues {
    s.saved
}

// Return current editable `IntegrationValues`.
fn draft_values(s: const IntegrationSettings&) -> IntegrationValues {
    s.draft
}

// Return configured selectable time zones.
fn time_zones(s: const IntegrationSettings&) -> const u8[..96][:] {
    s.time_zones_list
}

// Return emitted events accumulated so far.
fn events(s: const IntegrationSettings&) -> const IntegrationSettingsEvent[:] {
    s.event_log
}

// Take and clear emitted events.
fn take_events(s: IntegrationSettings&) -> IntegrationSettingsEvent[..16] {
    let out = s.event_log;
    s.event_log.resize(0);
    out
}

// Clear accumulated events.
fn clear_events(s: IntegrationSettings&) {
    s.event_log.resize(0);
}

// Return whether there are unsaved modifications.
fn is_dirty(s: const IntegrationSettings&) -> bool {
    !integration_values_eq(s.draft, s.saved)
}

// Return whether the current draft site URL is syntactically valid.
fn is_url_valid(s: const IntegrationSettings&) -> bool {
    is_valid_site_address(s.draft.site_url)
}

// Return whether changes can currently be saved (`is_dirty()` and valid URL when enabled).
fn can_save(s: const IntegrationSettings&) -> bool {
    s.is_dirty() && (!s.draft.enabled || s.is_url_valid())
}

// Toggle the master enabled switch.
fn toggle_enabled(s: IntegrationSettings&) {
    s.draft.enabled = !s.draft.enabled;
    if !s.draft.enabled {
        s.tz_open = false;
    }
    push_event(s, IntegrationSettingsEvent.Toggled { enabled: s.draft.enabled });
}

// Toggle API key mask/reveal mode.
fn toggle_key_reveal(s: IntegrationSettings&) {
    s.key_revealed = !s.key_revealed;
    s.key_editor.masked = !s.key_revealed;
}

// Generate a fresh deterministic-prefix API key and reveal it for copying (no toast, matching Rust).
fn generate_new_key(s: IntegrationSettings&) {
    s.gen_seq += 1;
    let new_key = format_generated_key(s.gen_seq);
    s.draft.api_key = new_key;
    s.key_revealed = true;
    s.key_just_generated = true;
    s.regenerated_at = kui_ui::now_secs();
    s.key_editor.masked = false;
    s.key_editor.set_text(s.draft.api_key);
    push_event(s, IntegrationSettingsEvent.KeyGenerated { key: s.draft.api_key });
}

// Copy the current draft API key to the system clipboard and display toast.
fn copy_api_key(s: IntegrationSettings&, ui: kui_ui::Ui&) {
    let _ = kui::clipboard_write(ui, s.draft.api_key);
    s.copied_at = kui_ui::now_secs();
    set_toast(s, kui::tr(ui, "API key copied to clipboard", "API 密钥已复制"));
    push_event(s, IntegrationSettingsEvent.KeyCopied { key: s.draft.api_key });
}

// Headless overload for copying API key without a Ui context.
fn copy_api_key(s: IntegrationSettings&) {
    s.copied_at = kui_ui::now_secs();
    set_toast(s, "API key copied to clipboard");
    push_event(s, IntegrationSettingsEvent.KeyCopied { key: s.draft.api_key });
}

// Programmatically update the draft site URL (strips leading `https://` / `http://`).
fn set_site_url(s: IntegrationSettings&, url: const u8[:]) {
    let clean = buf128(strip_url_scheme(trim_ws(url)));
    s.draft.site_url = clean;
    s.url_editor.set_text(s.draft.site_url);
}

// Select a time zone and close the timezone popover.
fn select_time_zone(s: IntegrationSettings&, zone: const u8[:]) {
    s.draft.time_zone = buf96(zone);
    s.tz_open = false;
}

// Discard unsaved edits and revert to `saved_values()`.
fn discard_changes(s: IntegrationSettings&) -> bool {
    if !s.is_dirty() { return false; }
    s.draft = s.saved;
    s.key_just_generated = false;
    s.tz_open = false;
    s.key_editor.set_text(s.saved.api_key);
    s.url_editor.set_text(s.saved.site_url);
    push_event(s, IntegrationSettingsEvent.Discarded { values: s.saved });
    true
}

// Validate and commit unsaved changes; re-masks API key (`key_revealed = false`) and shows Save toast.
fn save_changes(s: IntegrationSettings&, ui: kui_ui::Ui&) -> bool {
    if !s.can_save() { return false; }
    s.saved = s.draft;
    s.key_just_generated = false;
    s.key_revealed = false;
    s.key_editor.masked = true;
    set_toast(s, kui::tr(ui, "Integration settings saved", "集成设置已保存"));
    push_event(s, IntegrationSettingsEvent.Saved { values: s.saved });
    true
}

// Headless overload for committing changes without a Ui context.
fn save_changes(s: IntegrationSettings&) -> bool {
    if !s.can_save() { return false; }
    s.saved = s.draft;
    s.key_just_generated = false;
    s.key_revealed = false;
    s.key_editor.masked = true;
    set_toast(s, "Integration settings saved");
    push_event(s, IntegrationSettingsEvent.Saved { values: s.saved });
    true
}

// --- Pre-Render Interaction Handling (Zero 1-Frame Stale Bugs) ---

fn update_editors(s: IntegrationSettings&, ui: kui_ui::Ui&, base: u64) -> bool {
    var handled_escape = false;

    // 1. Handle blur on previously focused editor BEFORE live input.
    let blurred: u64 = if s.last_focused_ed != 0 && ui.focused_eid != s.last_focused_ed {
        s.last_focused_ed
    } else {
        0
    };
    if blurred != 0 {
        if blurred == s.key_editor.id {
            s.draft.api_key = buf128(trim_ws(s.key_editor.text_value()));
        } else if blurred == s.url_editor.id {
            let clean = buf128(trim_ws(strip_url_scheme(s.url_editor.text_value())));
            s.draft.site_url = clean;
            s.url_editor.set_text(clean);
        }
    }

    // 2. Live input on API key editor.
    if ui.is_focused(s.key_editor.id) {
        let kev = kui::edit_input(s.key_editor, ui);
        if kev == kui::EditEvent.Changed {
            s.draft.api_key = buf128(trim_ws(s.key_editor.text_value()));
        } else if kev == kui::EditEvent.Submitted {
            s.draft.api_key = buf128(trim_ws(s.key_editor.text_value()));
            ui.set_focus(base);
        }
    }

    // 3. Live input on Site address editor (strip scheme live, trim on submit/blur, revert on Escape).
    if ui.is_focused(s.url_editor.id) {
        let uev = kui::edit_input(s.url_editor, ui);
        if uev == kui::EditEvent.Changed {
            let raw = s.url_editor.text_value();
            let stripped = strip_url_scheme(raw);
            let stripped_buf = buf128(stripped);
            s.draft.site_url = stripped_buf;
            if stripped.len != raw.len {
                s.url_editor.set_text(stripped_buf);
            }
        } else if uev == kui::EditEvent.Submitted {
            let clean = buf128(trim_ws(strip_url_scheme(s.url_editor.text_value())));
            s.draft.site_url = clean;
            s.url_editor.set_text(clean);
            ui.set_focus(base);
        } else if uev == kui::EditEvent.Cancelled {
            s.draft.site_url = s.saved.site_url;
            s.url_editor.set_text(s.saved.site_url);
            ui.set_focus(base);
            handled_escape = true;
        }
    }

    // 4. Live input on Time zone search editor.
    if s.tz_open && ui.is_focused(s.tz_search_editor.id) {
        let sev = kui::edit_input(s.tz_search_editor, ui);
        if sev == kui::EditEvent.Changed {
            s.tz_query = buf96(s.tz_search_editor.text_value());
        } else if sev == kui::EditEvent.Cancelled {
            s.tz_open = false;
            ui.set_focus(base);
            handled_escape = true;
        }
    }

    handled_escape
}

fn check_tz_option_clicks(s: IntegrationSettings&, ui: const kui_ui::Ui&, base: u64) -> bool {
    var zi: i64 = 0;
    while zi < s.time_zones_list.len {
        if ui.was_clicked(tz_opt_eid(base, zi)) {
            let picked = s.time_zones_list[zi];
            s.select_time_zone(picked);
            return true;
        }
        zi += 1;
    }
    false
}

fn update_interactions(s: IntegrationSettings&, ui: kui_ui::Ui&, base: u64) {
    let handled_escape = update_editors(s, ui, base);
    let was_tz_open = s.tz_open;

    // Escape closes active timezone popover.
    if !handled_escape && s.tz_open && ui.key_pressed_named("Escape") {
        s.tz_open = false;
    }

    // Outside click dismisses active timezone popover cleanly.
    if s.tz_open {
        let pop_b = ui.bounds_of(tz_pop_eid(base));
        let btn_b = ui.bounds_of(tz_btn_eid(base));
        if pop_b.size.width > 1.0 && pop_b.size.height > 1.0 {
            var ev_i: i64 = 0;
            while ev_i < ui.events.len {
                let ev = ui.events[ev_i];
                if ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1 {
                    let pt = kui_ui::point(ev.x, ev.y);
                    if !pop_b.contains(pt) && !btn_b.contains(pt) {
                        s.tz_open = false;
                        break;
                    }
                }
                ev_i += 1;
            }
        }
    }

    // Popover option click (takes priority while open).
    var picked_tz = false;
    if was_tz_open {
        picked_tz = check_tz_option_clicks(s, ui, base);
    }

    // Trigger & action button clicks.
    if !picked_tz && ui.was_clicked(tz_btn_eid(base)) {
        s.tz_open = !was_tz_open;
        if s.tz_open {
            ui.set_focus(s.tz_search_editor.id);
        }
    }
    if ui.was_clicked(key_reveal_eid(base)) {
        s.toggle_key_reveal();
    }
    if ui.was_clicked(key_copy_eid(base)) {
        s.copy_api_key(ui);
    }
    if ui.was_clicked(key_regen_eid(base)) {
        s.generate_new_key();
    }
    if ui.was_clicked(discard_btn_eid(base)) {
        let _ = s.discard_changes();
    }
    if ui.was_clicked(save_btn_eid(base)) {
        let _ = s.save_changes(ui);
    }

    // Track focused editor ID for next-frame blur detection.
    var cur_ed: u64 = 0;
    if ui.focused_eid == s.key_editor.id {
        cur_ed = s.key_editor.id;
    } else if ui.focused_eid == s.url_editor.id {
        cur_ed = s.url_editor.id;
    } else if ui.focused_eid == s.tz_search_editor.id {
        cur_ed = s.tz_search_editor.id;
    }
    s.last_focused_ed = cur_ed;
}

// --- Shared Visual & Tactile Helpers ---

fn pro_card_shadow_token(dark: bool) -> kgpui::BoxShadow {
    if dark {
        return kui_ui::box_shadow(kgpui::black().opacity(0.38), kui_ui::point(0.0, 2.0), 8.0, -1.0);
    }
    kui_ui::box_shadow(kgpui::black().opacity(0.045), kui_ui::point(0.0, 4.0), 12.0, -2.0)
}

fn build_tactile_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    height_px: f32,
    radius: f32,
    rest_bg: kgpui::Hsla,
    hover_bg: kgpui::Hsla,
    rest_border: kgpui::Hsla,
    hover_border: kgpui::Hsla,
    selected: bool,
    expanded_flag: bool,
    full_w: bool,
    content: kui_ui::El,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let sel_t = kui::pro_phase(ui, eid_key(eid, "sel"), selected, 0.20, 0.20);
    let bg_c = kui::pro_mix_color(rest_bg, hover_bg, max(hov, sel_t * 0.65));
    let bdr_c = kui::pro_mix_color(rest_border, hover_border, max(hov, sel_t));
    let dy: f32 = if rm { 0.0 } else { 0.5 * prs };

    var inner = kui_ui::div(ui).relative().top(dy).h_full().flex_row().items_center().child(content);
    if full_w { inner = inner.w_full(); }

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(selected)
        .expanded(expanded_flag)
        .tab_index(0)
        .h(height_px)
        .rounded(radius)
        .bg(bg_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .child(inner);
    if bdr_c.a > 0.001 {
        btn = btn.border_1().border_color(bdr_c);
    }
    if full_w {
        btn = btn.w_full();
    } else {
        btn = btn.flex_none();
    }
    btn
}

fn build_tactile_icon_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    icon: kui::ProIcon,
    side: f32,
    active: bool,
    p: kui::ProPalette,
    rm: bool,
) -> kui_ui::El {
    let hov = kui::pro_snappy(ui, eid_key(eid, "hov"), ui.is_hovered(eid));
    let prs = kui::pro_snappy(ui, eid_key(eid, "prs"), ui.control_pressed(eid));
    let act = kui::pro_phase(ui, eid_key(eid, "act"), active, 0.18, 0.18);
    let base_bg = kui::pro_mix_color(kgpui::transparent_black(), p.chip, act);
    let face_bg = kui::pro_mix_color(base_bg, p.hover, hov * (1.0 - 0.35 * act));
    let fg = kui::pro_mix_color(kui::pro_mix_color(p.muted, p.ink, act), p.ink, hov * 0.75);
    let base_icon = max(12.0, min(16.0, round(side * 0.56)));
    let icon_px: f32 = if rm { base_icon } else { base_icon * (1.0 - 0.10 * prs) };

    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(aria)
        .selected(active)
        .tab_index(0)
        .size(side)
        .flex_none()
        .rounded(7.0)
        .bg(face_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui::pro_icon(ui, icon, icon_px, fg))
}

// --- Loop-Safe Extracted UI Builders (libtcc -O2 safe) ---

fn build_loading_card(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette, rm: bool) -> kui_ui::El {
    let phase: f32 = if rm { 0.3 } else { 0.5 };
    let pulse: f32 = if rm {
        0.55
    } else {
        (0.42 + 0.26 * abs(sin((phase as f64) * TAU))) as f32
    };
    let bar_bg = p.chip_hover.opacity(pulse);

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(560.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .p(16.0)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .id_u64(skel_header_eid(base))
                .w_full()
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 40.0, 40.0, 8.0, phase).id_u64(skel_avatar_eid(base)).flex_none())
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(6.0)
                        .child(kui_ui::div(ui).w_full().max_w(160.0).h(15.0).rounded(4.0).bg(bar_bg))
                        .child(kui_ui::div(ui).w_full().max_w(240.0).h(12.0).rounded(4.0).bg(bar_bg))
                )
        )
        .child(kui_ui::div(ui).w_full().max_w(520.0).h(36.0).rounded(8.0).bg(bar_bg))
        .child(kui_ui::div(ui).w_full().max_w(520.0).h(36.0).rounded(8.0).bg(bar_bg))
        .child(kui_ui::div(ui).w_full().max_w(520.0).h(36.0).rounded(8.0).bg(bar_bg));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Loading integration settings", "正在加载集成设置"))
        .busy(true)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card)
}

fn build_empty_card(ui: kui_ui::Ui&, base: u64, p: kui::ProPalette, rm: bool) -> kui_ui::El {
    let cta_lbl = kui::tr(ui, "Connect Shopify store", "连接示例店铺");
    let cta_btn = build_tactile_btn(
        ui,
        empty_connect_eid(base),
        cta_lbl,
        28.0,
        7.0,
        p.card,
        p.chip_hover,
        p.line_strong,
        p.line_strong,
        false,
        false,
        false,
        kui_ui::div(ui)
            .px_pad(10.0)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, cta_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap()),
        p,
        rm,
    );

    let card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(560.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .py_pad(48.0)
        .px_pad(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .rounded(10.0)
                .bg(p.chip)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Link, 18.0, p.muted))
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "No integration connected", "尚未连接外部服务"))
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Connect a commerce, analytics, or billing service to configure sync credentials.",
                    "连接电商、分析或计费服务后即可在此配置同步密钥与域名。",
                ),
            )
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center()
        )
        .child(kui_ui::div(ui).pt(4.0).child(cta_btn));

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "No integration connected", "尚未连接外部服务"))
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card)
}

fn build_tz_list(
    ui: kui_ui::Ui&,
    base: u64,
    zones: const u8[..96][:],
    query: const u8[:],
    selected_zone: const u8[:],
    p: kui::ProPalette,
) -> kui_ui::El {
    var list_el = kui_ui::div(ui)
        .id_u64(tz_scroll_eid(base))
        .w_full()
        .max_h(184.0)
        .overflow_y_scroll()
        .flex_col()
        .gap(1.0);

    var matched: i64 = 0;
    var zi: i64 = 0;
    while zi < zones.len {
        let zone = zones[zi];
        if contains_ci(zone, query) {
            matched += 1;
            let is_sel = bytes_eq(zone, selected_zone);
            let row = kui_ui::div(ui)
                .id_u64(tz_opt_eid(base, zi))
                .role(kgpui::Role.Button)
                .aria_label(zone)
                .selected(is_sel)
                .tab_index(0)
                .w_full()
                .min_h(30.0)
                .px_pad(8.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .cursor_pointer()
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .child(
                    kui_ui::text_el(ui, zone)
                        .min_w_0()
                        .truncate()
                        .text_size(12.5)
                        .text_color(p.ink)
                )
                .child(kui::pro_check_draw(
                    ui,
                    tz_chk_eid(base, zi),
                    is_sel,
                    13.5,
                    false,
                    p.blue,
                ));
            list_el = list_el.child(row);
        }
        zi += 1;
    }

    if matched == 0 {
        list_el = list_el.child(
            kui_ui::div(ui)
                .w_full()
                .py_pad(10.0)
                .px_pad(8.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No matching time zones", "无匹配的时区"))
                        .text_size(12.0)
                        .text_color(p.muted)
                )
        );
    }

    list_el
}

// --- Main Render Function ---

fn render(s: IntegrationSettings&, ui: kui_ui::Ui&) -> kui_ui::El {
    if !s.initialized {
        init_integration_settings(s, "integration-settings");
    }
    let sid = s.id_str();
    let base = kui_ui::eid_hash(sid);
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();

    // Measure container width via `ui.bounds_of(base)` (< 420px triggers compact padding).
    let measured = ui.bounds_of(base).size.width;
    if s.last_vp_w > 0.0 && abs(s.last_vp_w - ui.viewport_w) > 0.5 {
        s.measured_width = ui.viewport_w;
    } else if measured > 10.0 {
        s.measured_width = measured;
    } else {
        s.measured_width = ui.viewport_w;
    }
    s.last_vp_w = ui.viewport_w;
    let narrow = s.measured_width < 420.0;
    let sec_pad: f32 = if narrow { 14.0 } else { 16.0 };

    // 1. Loading skeleton state.
    if s.loading {
        return build_loading_card(ui, base, p, rm);
    }

    // 2. Empty state (handle Connect CTA BEFORE rendering so state switches in the SAME frame).
    if s.empty {
        if ui.was_clicked(empty_connect_eid(base)) {
            s.empty = false;
        }
        if s.empty {
            return build_empty_card(ui, base, p, rm);
        }
    }

    // 3. Process ALL editors, Escape, outside-clicks, popover rows, and action buttons BEFORE building UI.
    update_interactions(s, ui, base);

    // 4. Process monochrome master switch BEFORE building Header, Fold Body, and Save Bar.
    let display_name = kui::tr(ui, s.name, s.name_zh);
    let sw_aria = str(display_name, " sync");
    let sw_el, sw_next = kui::pro_switch_aria(ui, switch_id_str(sid), s.draft.enabled, sw_aria, 34.0, 20.0, false);
    if sw_next != s.draft.enabled {
        s.toggle_enabled();
    }

    // 5. Recent feedback timers (strictly gated by `!rm` so reduced motion never spins RAF).
    let recently_copied = s.copied_at >= 0.0 && (now - s.copied_at) < 1.8;
    let recently_regen = s.regenerated_at >= 0.0 && (now - s.regenerated_at) < 1.8;
    if (recently_copied || recently_regen) && !rm {
        ui.request_animation_frame();
    }

    // 6. Header: 40x40 rounded(10) brand tile + 15px title + rounded(5) count badge + pro_swap_label meta + switch.
    let provider_tile = if eq_ignore_ascii_case(s.provider, "shopify") {
        kui_ui::div(ui)
            .id_u64(provider_tile_eid(base))
            .size(40.0)
            .flex_none()
            .rounded(10.0)
            .bg(if p.dark { kui_ui::rgb(0x27272b) } else { kui_ui::rgb(0xf4f4f5) })
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::svg_el(ui, SHOPIFY_BAG_SVG, 22.0, 24.0, kgpui::white()))
    } else {
        kui::pro_app_tile(ui, s.provider, 40.0).id_u64(provider_tile_eid(base))
    };

    let meta_line = if s.draft.enabled {
        kui::tr(ui, s.meta, s.meta_zh)
    } else {
        kui::tr(
            ui,
            "Sync paused — webhooks and scheduled imports are stopped",
            "同步已暂停 — Webhook 与定时导入已挂起",
        )
    };

    var title_row = kui_ui::div(ui)
        .w_full()
        .min_w_0()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, display_name)
                .min_w_0()
                .truncate()
                .text_size(15.0)
                .font_medium()
                .text_color(p.strong)
        );
    if s.has_count {
        title_row = title_row.child(
            kui_ui::div(ui)
                .id_u64(count_badge_eid(base))
                .h(18.0)
                .px_pad(5.5)
                .flex_none()
                .rounded(5.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, str(s.count))
                        .text_size(11.0)
                        .font_medium()
                        .text_color(p.text)
                        .whitespace_nowrap()
                )
        );
    }

    let header = kui_ui::div(ui)
        .w_full()
        .p(sec_pad)
        .flex_row()
        .items_center()
        .gap(12.0)
        .child(provider_tile)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .gap(2.0)
                .child(title_row)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .min_w_0()
                        .overflow_hidden()
                        .child(kui::pro_swap_label(
                            ui,
                            hdr_meta_eid(base),
                            meta_line,
                            12.0,
                            p.muted,
                            false,
                        ))
                )
        )
        .child(sw_el);

    // 7. Foldable configuration body (`pro_fold` 318px, 3 full-width `border_t_1()` sections).
    let body_amt = kui::pro_phase(ui, settings_fold_phase_eid(base), s.draft.enabled, 0.24, 0.24);
    var has_fold_body = false;
    var fold_body = kui_ui::div(ui);

    if s.draft.enabled || body_amt > 0.002 {
        has_fold_body = true;

        // 7a. Section 1: API key (ONE unified h=36 rounded=8 bar with input_line | Eye | Copy | Regenerate).
        s.key_editor.masked = !s.key_revealed;
        let key_ed_el = kui::input_line(
            ui,
            s.key_editor,
            "sk_live_...",
            12.5,
            22.0,
            p.ink,
            p.faint,
            p.accent_soft,
        );

        let reveal_aria = if s.key_revealed {
            kui::tr(ui, "Hide API key", "隐藏 API 密钥")
        } else {
            kui::tr(ui, "Reveal API key", "显示 API 密钥")
        };
        let reveal_btn = build_tactile_icon_btn(
            ui,
            key_reveal_eid(base),
            reveal_aria,
            kui::ProIcon.Eye,
            28.0,
            s.key_revealed,
            p,
            rm,
        );

        let copy_lbl = if recently_copied {
            kui::tr(ui, "Copied", "已复制")
        } else {
            kui::tr(ui, "Copy", "复制")
        };
        let copy_icon_slot = kui_ui::div(ui)
            .relative()
            .size(14.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .opacity(if recently_copied { 0.0 } else { 1.0 })
                    .child(kui::pro_icon(ui, kui::ProIcon.Copy, 13.5, p.muted))
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .inset_0()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .opacity(if recently_copied { 1.0 } else { 0.0 })
                    .child(kui::pro_check_draw(
                        ui,
                        key_copy_chk_eid(base),
                        recently_copied,
                        14.0,
                        false,
                        p.green,
                    ))
            );
        let copy_btn = build_tactile_btn(
            ui,
            key_copy_eid(base),
            kui::tr(ui, "Copy API key", "复制 API 密钥"),
            28.0,
            6.0,
            if recently_copied { p.green_soft } else { kgpui::transparent_black() },
            p.hover,
            kgpui::transparent_black(),
            kgpui::transparent_black(),
            recently_copied,
            false,
            false,
            kui_ui::div(ui)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(copy_icon_slot)
                .child(kui::pro_swap_label(
                    ui,
                    key_copy_lbl_eid(base),
                    copy_lbl,
                    12.0,
                    if recently_copied { p.green_ink } else { p.text },
                    true,
                )),
            p,
            rm,
        );

        let regen_lbl = if recently_regen {
            kui::tr(ui, "Regenerated", "已重新生成")
        } else {
            kui::tr(ui, "Regenerate", "重新生成")
        };
        let regen_icon_slot = kui_ui::div(ui)
            .relative()
            .size(14.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .opacity(if recently_regen { 0.0 } else { 1.0 })
                    .child(kui::pro_icon(ui, kui::ProIcon.KeyLock, 13.5, p.muted))
            )
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .inset_0()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .opacity(if recently_regen { 1.0 } else { 0.0 })
                    .child(kui::pro_check_draw(
                        ui,
                        key_regen_chk_eid(base),
                        recently_regen,
                        14.0,
                        false,
                        p.green,
                    ))
            );
        let regen_btn = build_tactile_btn(
            ui,
            key_regen_eid(base),
            kui::tr(ui, "Generate a new API key", "生成新的 API 密钥"),
            28.0,
            6.0,
            if recently_regen { p.green_soft } else { p.card },
            p.hover,
            if recently_regen { p.green.opacity(0.38) } else { p.line },
            p.line_strong,
            recently_regen,
            false,
            false,
            kui_ui::div(ui)
                .px_pad(10.0)
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(regen_icon_slot)
                .child(kui::pro_swap_label(
                    ui,
                    key_regen_lbl_eid(base),
                    regen_lbl,
                    12.5,
                    if recently_regen { p.green_ink } else { p.strong },
                    true,
                )),
            p,
            rm,
        );

        let key_bar = kui_ui::div(ui)
            .id_u64(key_bar_eid(base))
            .w_full()
            .h(36.0)
            .pl(10.0)
            .pr(4.0)
            .rounded(8.0)
            .bg(if s.key_just_generated { p.green_soft } else { p.subtle })
            .border_1()
            .border_color(if s.key_just_generated {
                p.green.opacity(0.38)
            } else if ui.is_focused(s.key_editor.id) {
                p.focus
            } else {
                p.line
            })
            .flex_row()
            .items_center()
            .gap(3.0)
            .child(key_ed_el)
            .child(reveal_btn)
            .child(copy_btn)
            .child(regen_btn);

        var key_section = kui_ui::div(ui)
            .id_u64(key_section_eid(base))
            .w_full()
            .p(sec_pad)
            .border_t_1()
            .border_color(p.line)
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "API key", "API 访问密钥"))
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.ink)
            )
            .child(key_bar);

        let new_key_amt = kui::pro_phase(ui, new_key_fold_phase_eid(base), s.key_just_generated, 0.24, 0.24);
        if s.key_just_generated || new_key_amt > 0.002 {
            let notice = kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "New key generated — copy it now and save changes to activate.",
                    "已生成新密钥——请立即复制并点击下方保存以生效。",
                ),
            )
                .w_full()
                .text_size(12.0)
                .text_color(p.green_ink);
            key_section = key_section.child(
                kui::pro_fold(ui, new_key_fold_eid(base), new_key_amt, 18.0, notice)
                    .mt(-6.0 * (1.0 - new_key_amt))
            );
        }

        // 7b. Section 2: Site address (icon+text status + https:// input_line + trailing 15px icon + hint).
        let url_valid = s.is_url_valid();
        let url_ed_el = kui::input_line(
            ui,
            s.url_editor,
            "yourstore.com",
            13.0,
            22.0,
            p.ink,
            p.faint,
            p.accent_soft,
        );
        let url_hint_text = if url_valid {
            kui::tr(ui, s.site_hint, s.site_hint_zh)
        } else {
            kui::tr(
                ui,
                "Enter a valid domain name such as lumen-studio.com (no spaces or protocol).",
                "请输入合法的站点域名，例如 lumen-studio.com（不含空格）。",
            )
        };
        let url_icon_kind = if url_valid { kui::ProIcon.Check } else { kui::ProIcon.AlertTriangle };
        let url_icon_color = if url_valid { p.green } else { p.red };

        let url_section = kui_ui::div(ui)
            .id_u64(url_section_eid(base))
            .w_full()
            .p(sec_pad)
            .border_t_1()
            .border_color(p.line)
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
                        kui_ui::text_el(ui, kui::tr(ui, "Site address", "站点域名地址"))
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.ink)
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(url_status_eid(base))
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .gap(4.0)
                            .child(kui::pro_icon(ui, url_icon_kind, 12.5, url_icon_color))
                            .child(
                                kui_ui::text_el(
                                    ui,
                                    if url_valid {
                                        kui::tr(ui, "Verified format", "域名格式有效")
                                    } else {
                                        kui::tr(ui, "Invalid domain", "无效域名")
                                    },
                                )
                                    .text_size(11.5)
                                    .font_medium()
                                    .text_color(if url_valid { p.green_ink } else { p.red_ink })
                                    .whitespace_nowrap()
                            )
                    )
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(url_bar_eid(base))
                    .w_full()
                    .h(34.0)
                    .px_pad(10.0)
                    .rounded(8.0)
                    .bg(if url_valid { p.card } else { p.red_soft })
                    .border_1()
                    .border_color(if !url_valid {
                        p.red.opacity(0.45)
                    } else if ui.is_focused(s.url_editor.id) {
                        p.focus
                    } else {
                        p.line
                    })
                    .flex_row()
                    .items_center()
                    .gap(2.0)
                    .child(
                        kui_ui::text_el(ui, "https://")
                            .flex_none()
                            .text_size(13.0)
                            .text_color(p.faint)
                            .whitespace_nowrap()
                    )
                    .child(url_ed_el)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(url_trail_icon_eid(base))
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .child(kui::pro_icon(ui, url_icon_kind, 15.0, url_icon_color))
                    )
            )
            .child(
                kui_ui::text_el(ui, url_hint_text)
                    .w_full()
                    .text_size(12.0)
                    .text_color(if url_valid { p.muted } else { p.red_ink })
            );

        // 7c. Section 3: Time zone trigger + floating popover ABOVE trigger (`bottom(58.0)`).
        let tz_open = s.tz_open;
        let tz_trig = build_tactile_btn(
            ui,
            tz_btn_eid(base),
            str(kui::tr(ui, "Time zone", "同步时区"), ": ", s.draft.time_zone),
            34.0,
            8.0,
            p.card,
            p.card,
            if tz_open { p.line_strong } else { p.line },
            p.line_strong,
            tz_open,
            tz_open,
            true,
            kui_ui::div(ui)
                .w_full()
                .px_pad(10.0)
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
                        .child(kui::pro_icon(ui, kui::ProIcon.Clock, 15.0, p.muted))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w_0()
                                .overflow_hidden()
                                .child(kui::pro_swap_label(
                                    ui,
                                    tz_cur_lbl_eid(base),
                                    s.draft.time_zone,
                                    13.0,
                                    p.ink,
                                    false,
                                ))
                        )
                )
                .child(kui::pro_icon(
                    ui,
                    if tz_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                    15.0,
                    p.muted,
                )),
            p,
            rm,
        );

        var tz_section = kui_ui::div(ui)
            .id_u64(tz_section_eid(base))
            .w_full()
            .p(sec_pad)
            .border_t_1()
            .border_color(p.line)
            .relative()
            .flex_col()
            .gap(6.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Time zone", "同步时区"))
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.ink)
            )
            .child(tz_trig);

        let tz_amt = kui::pro_phase(ui, tz_pres_eid(base), tz_open, 0.20, 0.15);
        if tz_open || tz_amt > 0.003 {
            let tz_search_row = kui_ui::div(ui)
                .w_full()
                .h(30.0)
                .px_pad(8.0)
                .mb(4.0)
                .border_b_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Search, 13.5, p.muted))
                .child(kui::input_line(
                    ui,
                    s.tz_search_editor,
                    "Search time zones...",
                    12.5,
                    20.0,
                    p.ink,
                    p.faint,
                    p.accent_soft,
                ));

            let tz_list = build_tz_list(ui, base, s.time_zones_list, s.tz_query, s.draft.time_zone, p);
            let tz_menu = kui_ui::div(ui)
                .w_full()
                .p(4.0)
                .rounded(10.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line_strong)
                .shadow_lg()
                .flex_col()
                .child(tz_search_row)
                .child(tz_list);

            let dy: f32 = if rm { 0.0 } else { 5.0 * (1.0 - tz_amt) };
            tz_section = tz_section.child(
                kui_ui::div(ui)
                    .id_u64(tz_pop_eid(base))
                    .overlay()
                    .absolute()
                    .bottom(58.0 - dy)
                    .left(sec_pad)
                    .right(sec_pad)
                    .opacity(tz_amt)
                    .child(tz_menu)
            );
        }

        let sections_col = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .child(key_section)
            .child(url_section)
            .child(tz_section);

        fold_body = kui::pro_fold(ui, settings_fold_eid(base), body_amt, 318.0, sections_col);
    }

    // 8. Animated Dirty Save Bar (`pro_presence` 0.22s / 0.18s, `h(48.0 * amt)`).
    let dirty = s.is_dirty();
    let can_save = s.can_save();
    let bar_amt = kui::pro_phase(ui, dirty_pres_eid(base), dirty, 0.22, 0.18);

    var card = kui_ui::div(ui)
        .id_u64(card_eid(base))
        .w_full()
        .max_w(560.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow(pro_card_shadow_token(p.dark))
        .flex_col()
        .child(header);

    if has_fold_body {
        card = card.child(fold_body);
    }

    if dirty || bar_amt > 0.003 {
        let dirty_note = if !can_save && s.draft.enabled {
            kui::tr(ui, "Fix invalid site address to save", "请先修正站点域名后再保存")
        } else {
            kui::tr(ui, "Unsaved changes", "有未保存的更改")
        };
        let note_color = if !can_save && s.draft.enabled { p.red_ink } else { p.text };

        let disc_lbl = kui::tr(ui, "Discard", "放弃");
        let discard_btn = build_tactile_btn(
            ui,
            discard_btn_eid(base),
            disc_lbl,
            28.0,
            7.0,
            p.card,
            p.chip_hover,
            p.line_strong,
            p.line_strong,
            false,
            false,
            false,
            kui_ui::div(ui)
                .px_pad(9.0)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, disc_lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap()),
            p,
            rm,
        );

        let save_lbl = kui::tr(ui, "Save changes", "保存更改");
        let save_btn = if can_save {
            build_tactile_btn(
                ui,
                save_btn_eid(base),
                save_lbl,
                28.0,
                7.0,
                p.primary,
                kui::pro_mix_color(p.primary, p.on_primary, 0.12),
                kgpui::transparent_black(),
                kgpui::transparent_black(),
                false,
                false,
                false,
                kui_ui::div(ui)
                    .px_pad(9.0)
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui_ui::text_el(ui, save_lbl).text_size(12.5).font_medium().text_color(p.on_primary).whitespace_nowrap()),
                p,
                rm,
            )
        } else {
            kui_ui::div(ui)
                .id_u64(save_btn_eid(base))
                .role(kgpui::Role.Button)
                .aria_label(save_lbl)
                .tab_index(-1)
                .disabled(true)
                .h(28.0)
                .px_pad(12.0)
                .flex_none()
                .rounded(6.0)
                .bg(p.primary)
                .opacity(0.40)
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, save_lbl)
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.on_primary)
                        .whitespace_nowrap()
                )
        };

        let save_bar = kui_ui::div(ui)
            .id_u64(dirty_bar_eid(base))
            .w_full()
            .h(48.0 * bar_amt)
            .opacity(bar_amt)
            .overflow_hidden()
            .border_t_1()
            .border_color(p.line)
            .bg(p.subtle)
            .px_pad(if narrow { 12.0 } else { 16.0 })
            .flex_row()
            .items_center()
            .justify_between()
            .gap(10.0)
            .child(
                kui_ui::text_el(ui, dirty_note)
                    .flex_1()
                    .min_w_0()
                    .truncate()
                    .text_size(12.5)
                    .text_color(note_color)
            )
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(discard_btn)
                    .child(save_btn)
            );
        card = card.child(save_bar);
    }

    // 9. Centered Root Shell + Floating Toast Overlay (Copy & Save ONLY; zero RAF spin under reduced motion).
    var root = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Region)
        .aria_label(display_name)
        .tab_index(0)
        .w_full()
        .relative()
        .flex_col()
        .items_center()
        .child(card);

    if s.toast_msg.len > 0 && s.toast_timer.started >= 0.0 {
        let prev_redraw = ui.needs_redraw;
        let toast_el = kui::pro_timed_toast(ui, toast_eid(base), s.toast_timer, s.toast_msg).overlay();
        if rm { ui.needs_redraw = prev_redraw; }
        root = root.child(toast_el);
    }

    root
}

// --- Session-Isolated Preview Demo (previews[16] + per-slot unique editor IDs) ---

var previews: IntegrationSettings[16] = [IntegrationSettings {}; 16];

fn preview_slot_id(slot: i64) -> u8[..48] {
    if slot == 0 { return buf48("integration-settings"); }
    buf48(str("integration-settings-", slot))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let card .= previews[slot];
    if kui_ui::begin_demo(ui, PREVIEW_DEMO_KEYS[slot]) {
        let sid = preview_slot_id(slot);
        init_integration_settings(card, sid);
    }
    card.render(ui)
}
