// SettingsPrivacy — Personal privacy settings screen with ad measurement, product analytics,
// model training controls, expandable browser cookie drawer & telemetry footprint bar,
// product update emails, active device sessions with revocation, workspace/public shared-chat
// links with dynamic view bars, clipboard copy with 1.8s expiry, hover-reveal revocation,
// and ZIP data export / delete-all-chats confirmation danger zone inside AppShell (Settings
// preset) or standalone mode.
// 1:1 source-level pure-K port of KUI registry/src/components/settings_privacy.rs.

namespace kui_settings_privacy;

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
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const MAX_SESSIONS: i64 = 16;
const MAX_SHARED_CHATS: i64 = 16;

const SIGN_OUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const LAPTOP_SVG: const u8[:] = "<path d=\"M20.4999 16.5V8.5C20.4999 6.14298 20.4999 4.96447 19.7676 4.23223C19.0354 3.5 17.8569 3.5 15.4999 3.5H8.49988C6.14286 3.5 4.96434 3.5 4.23211 4.23223C3.49988 4.96447 3.49988 6.14298 3.49988 8.5V16.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M21.9841 20.5H2.01567C1.63273 20.5 1.38367 20.1088 1.55493 19.7764L3.49988 16.5H20.4999L22.4448 19.7764C22.6161 20.1088 22.367 20.5 21.9841 20.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const MOBILE_SVG: const u8[:] = "<path d=\"M13.5 2H10.5C8.14298 2 6.96447 2 6.23223 2.73223C5.5 3.46447 5.5 4.64298 5.5 7V17C5.5 19.357 5.5 20.5355 6.23223 21.2678C6.96447 22 8.14298 22 10.5 22H13.5C15.857 22 17.0355 22 17.7678 21.2678C18.5 20.5355 18.5 19.357 18.5 17V7C18.5 4.64298 18.5 3.46447 17.7678 2.73223C17.0355 2 15.857 2 13.5 2Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.125 19H12M12.25 19C12.25 19.1381 12.1381 19.25 12 19.25C11.8619 19.25 11.75 19.1381 11.75 19C11.75 18.8619 11.8619 18.75 12 18.75C12.1381 18.75 12.25 18.8619 12.25 19Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const DESKTOP_SVG: const u8[:] = "<path d=\"M14 21H16M14 21C13.1716 21 12.5 20.3284 12.5 19.5V17L12 17M14 21H10M10 21H8M10 21C10.8284 21 11.5 20.3284 11.5 19.5V17L12 17M12 17V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M16 3H8C5.17157 3 3.75736 3 2.87868 3.87868C2 4.75736 2 6.17157 2 9V11C2 13.8284 2 15.2426 2.87868 16.1213C3.75736 17 5.17157 17 8 17H16C18.8284 17 20.2426 17 21.1213 16.1213C22 15.2426 22 13.8284 22 11V9C22 6.17157 22 4.75736 21.1213 3.87868C20.2426 3 18.8284 3 16 3Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const CHAT_DOTS_SVG: const u8[:] = "<path d=\"M21.5 12C21.5 17.2467 17.2467 21.5 12 21.5C10.3719 21.5 8.8394 21.0904 7.5 20.3687C5.63177 19.362 4.37462 20.2979 3.26592 20.4658C3.09774 20.4913 2.93024 20.4302 2.80997 20.31C2.62741 20.1274 2.59266 19.8451 2.6935 19.6074C3.12865 18.5818 3.5282 16.6382 2.98341 15C2.6698 14.057 2.5 13.0483 2.5 12C2.5 6.75329 6.75329 2.5 12 2.5C17.2467 2.5 21.5 6.75329 21.5 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.1257 12H12.0007M8.125 12H8M16.125 12H16M12.2507 12C12.2507 12.1381 12.1388 12.25 12.0007 12.25C11.8627 12.25 11.7507 12.1381 11.7507 12C11.7507 11.8619 11.8627 11.75 12.0007 11.75C12.1388 11.75 12.2507 11.8619 12.2507 12ZM8.25 12C8.25 12.1381 8.13807 12.25 8 12.25C7.86193 12.25 7.75 12.1381 7.75 12C7.75 11.8619 7.86193 11.75 8 11.75C8.13807 11.75 8.25 11.8619 8.25 12ZM16.25 12C16.25 12.1381 16.1381 12.25 16 12.25C15.8619 12.25 15.75 12.1381 15.75 12C15.75 11.8619 15.8619 11.75 16 11.75C16.1381 11.75 16.25 11.8619 16.25 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const CHECK_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.1\"/>";

// --- Fixed-Buffer & Key Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn key_pair(base: u64, prefix: const u8[:], item_id: const u8[:]) -> u64 {
    kui_ui::eid_child(kui_ui::eid_child(base, prefix), item_id)
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    var n = min(s.len, 48);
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

fn buf80(s: const u8[:]) -> u8[..80] {
    var out: u8[..80] = [];
    var n = min(s.len, 80);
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

// --- Public Data Types & Events (1:1 Rust Parity) ---

// Form factor icon for an active sign-in session.
enum SessionDevice {
    Laptop,
    Mobile,
    Desktop,
}

fn render_device_icon(ui: kui_ui::Ui&, d: SessionDevice, side: f32, col: kgpui::Hsla) -> kui_ui::El {
    match d {
        Laptop => kui::pro_svg(ui, LAPTOP_SVG, side, 24.0, col),
        Mobile => kui::pro_svg(ui, MOBILE_SVG, side, 24.0, col),
        Desktop => kui::pro_svg(ui, DESKTOP_SVG, side, 24.0, col),
    }
}

// Active account session entry listed under Active sessions.
struct PrivacySession {
    id: u8[..48] = [],
    device: SessionDevice = SessionDevice.Laptop,
    name: u8[..64] = [],
    meta: u8[..128] = [],
    current: bool = false,
}

fn session_new(
    id: const u8[:],
    device: SessionDevice,
    name: const u8[:],
    meta: const u8[:],
    current: bool,
) -> PrivacySession {
    PrivacySession {
        id: buf48(id),
        device: device,
        name: buf64(name),
        meta: buf128(meta),
        current: current,
    }
}

// Audience scope of a chat shared by link.
enum SharedChatScope {
    Workspace,
    Public,
}

fn label(scope: SharedChatScope) -> const u8[:] {
    match scope {
        Workspace => "In the workspace",
        Public => "Public links",
    }
}

fn label_tr(scope: SharedChatScope, ui: const kui_ui::Ui&) -> const u8[:] {
    match scope {
        Workspace => kui::tr(ui, "In the workspace", "工作区内"),
        Public => kui::tr(ui, "Public links", "公开链接"),
    }
}

// One chat conversation shared by link.
struct SharedChatLink {
    id: u8[..48] = [],
    title: u8[..80] = [],
    scope: SharedChatScope = SharedChatScope.Workspace,
    shared: u8[..48] = [],
    views: i64 = 0,
    url: u8[..128] = [],
}

fn shared_chat_new(
    id: const u8[:],
    title: const u8[:],
    scope: SharedChatScope,
    shared: const u8[:],
    views: i64,
    url: const u8[:],
) -> SharedChatLink {
    SharedChatLink {
        id: buf48(id),
        title: buf80(title),
        scope: scope,
        shared: buf48(shared),
        views: max(0, views),
        url: buf128(url),
    }
}

// Optional browser cookie categories stored on the current device.
struct BrowserCookiePrefs {
    functional: bool = true,
    performance: bool = false,
}

// Complete personal privacy settings managed by SettingsPrivacyScreen.
struct PrivacyValues {
    ad_measurement: bool = false,
    product_analytics: bool = true,
    model_training: bool = false,
    cookies: BrowserCookiePrefs = BrowserCookiePrefs {},
    product_emails: bool = false,
    sessions: PrivacySession[..16] = [],
    shared_chats: SharedChatLink[..16] = [],
}

fn default_sessions() -> PrivacySession[..16] {
    var out: PrivacySession[..16] = [];
    out.push(session_new(
        "chrome-macos",
        SessionDevice.Laptop,
        "Chrome on macOS",
        "Vienna, Austria · Signed in with Google · 82.214.130.34",
        true,
    ));
    out.push(session_new(
        "safari-iphone",
        SessionDevice.Mobile,
        "Safari on iPhone",
        "Vienna, Austria · Active 3 hours ago",
        false,
    ));
    out.push(session_new(
        "desktop-windows",
        SessionDevice.Desktop,
        "Desktop app on Windows",
        "Berlin, Germany · Active 6 days ago",
        false,
    ));
    out
}

fn default_shared_chats() -> SharedChatLink[..16] {
    var out: SharedChatLink[..16] = [];
    out.push(shared_chat_new(
        "q4-pricing",
        "Q4 pricing review with Finance",
        SharedChatScope.Workspace,
        "Shared 2 days ago",
        14,
        "https://app.workspace.ai/share/q4-pricing",
    ));
    out.push(shared_chat_new(
        "onboarding-checklist",
        "Onboarding checklist for new hires",
        SharedChatScope.Workspace,
        "Shared last week",
        31,
        "https://app.workspace.ai/share/onboarding-checklist",
    ));
    out.push(shared_chat_new(
        "prompt-eval",
        "Prompt evaluation benchmark notes",
        SharedChatScope.Public,
        "Shared 5 days ago",
        89,
        "https://app.workspace.ai/p/prompt-eval",
    ));
    out
}

fn privacy_default() -> PrivacyValues {
    PrivacyValues {
        ad_measurement: false,
        product_analytics: true,
        model_training: false,
        cookies: BrowserCookiePrefs { functional: true, performance: false },
        product_emails: false,
        sessions: default_sessions(),
        shared_chats: default_shared_chats(),
    }
}

fn other_session_count(v: const PrivacyValues&) -> i64 {
    var count: i64 = 0;
    for i in 0..v.sessions.len {
        if !v.sessions[i].current {
            count += 1;
        }
    }
    count
}

fn shared_count(v: const PrivacyValues&, scope: SharedChatScope) -> i64 {
    var count: i64 = 0;
    for i in 0..v.shared_chats.len {
        if v.shared_chats[i].scope == scope {
            count += 1;
        }
    }
    count
}

// Sign out a single non-current session by id; returns false if not found or current.
fn sign_out_session(v: PrivacyValues&, id: const u8[:]) -> bool {
    var pos: i64 = -1;
    for i in 0..v.sessions.len {
        if v.sessions[i].id == id && !v.sessions[i].current {
            pos = i;
            break;
        }
    }
    if pos < 0 { return false; }
    let last = v.sessions.len - 1;
    for i in pos..last {
        v.sessions[i] = v.sessions[i + 1];
    }
    v.sessions.resize(last);
    true
}

// Sign out every session except the current device; returns how many sessions were revoked.
fn sign_out_other_sessions(v: PrivacyValues&) -> i64 {
    let before = v.sessions.len;
    var write: i64 = 0;
    for i in 0..before {
        if v.sessions[i].current {
            if write != i {
                v.sessions[write] = v.sessions[i];
            }
            write += 1;
        }
    }
    v.sessions.resize(write);
    before - write
}

// Stop sharing a chat link by id; returns true when removed.
fn stop_sharing_chat(v: PrivacyValues&, id: const u8[:]) -> bool {
    var pos: i64 = -1;
    for i in 0..v.shared_chats.len {
        if v.shared_chats[i].id == id {
            pos = i;
            break;
        }
    }
    if pos < 0 { return false; }
    let last = v.shared_chats.len - 1;
    for i in pos..last {
        v.shared_chats[i] = v.shared_chats[i + 1];
    }
    v.shared_chats.resize(last);
    true
}

fn enabled_optional_controls(v: const PrivacyValues&) -> i64 {
    var n: i64 = 0;
    if v.ad_measurement { n += 1; }
    if v.product_analytics { n += 1; }
    if v.model_training { n += 1; }
    if v.cookies.functional { n += 1; }
    if v.cookies.performance { n += 1; }
    n
}

// Dynamic max view scale over remaining chats (floored at 10, matching settings_privacy.rs:1957-1964).
fn compute_max_views(v: const PrivacyValues&) -> i64 {
    var mx: i64 = 10;
    for i in 0..v.shared_chats.len {
        if v.shared_chats[i].views > mx {
            mx = v.shared_chats[i].views;
        }
    }
    mx
}

fn chat_view_ratio(views: i64, max_views: i64) -> f32 {
    let denom: f32 = max(10, max_views) * 1.0;
    let raw: f32 = views / denom;
    if raw < 0.06 { return 0.06; }
    if raw > 1.0 { return 1.0; }
    raw
}

// Account identity displayed at the bottom of the settings sidebar.
struct SettingsPrivacyUser {
    name: u8[..128] = [],
    email: u8[..128] = [],
}

fn user_default() -> SettingsPrivacyUser {
    SettingsPrivacyUser {
        name: buf128("Alex Morgan"),
        email: buf128("alex@acme.com"),
    }
}

fn user_new(name: const u8[:], email: const u8[:]) -> SettingsPrivacyUser {
    SettingsPrivacyUser {
        name: buf128(name),
        email: buf128(email),
    }
}

// Events emitted by SettingsPrivacyScreen.
enum SettingsPrivacyEvent {
    Save { values: PrivacyValues },
    Export,
    DeleteChats,
    OpenPrivacyPolicy,
    Navigate { label: u8[..64] },
}

// Personal privacy settings screen (`settings-privacy`).
struct SettingsPrivacyScreen {
    id_str: const u8[:] = "settings-privacy",
    shell: kui::AppShell = kui::AppShell {
        id_str: "settings-privacy-shell",
        preset: kui::AppShellPreset.Settings,
        active_nav: 3,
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
    user: SettingsPrivacyUser = SettingsPrivacyUser {},
    values: PrivacyValues = PrivacyValues {},
    cookies_open: bool = false,
    active_scope: SharedChatScope = SharedChatScope.Workspace,
    copied_chat_id: u8[..48] = [],
    copied_at: f64 = -10.0,
    export_banner_open: bool = false,
    delete_confirm_open: bool = false,
    toast_kind: i64 = 0,
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    started_at: f64 = -1.0,
    page_width: f32 = 720.0,
    last_vp_w: f32 = 0.0,
    events: SettingsPrivacyEvent[..8] = [],
}

fn init_screen(s: SettingsPrivacyScreen&, id: const u8[:]) {
    s.id_str = id;
    s.shell = kui::app_shell_with_active(
        kui::app_shell_with_preset(
            kui::app_shell_new("settings-privacy-shell", kui::AppShellLayout.Inset),
            kui::AppShellPreset.Settings,
        ),
        3,
    );
    s.standalone = false;
    s.loading = false;
    s.empty = false;
    s.workspace = buf64("Acme");
    s.user = user_default();
    s.values = privacy_default();
    s.cookies_open = false;
    s.active_scope = SharedChatScope.Workspace;
    s.copied_chat_id.resize(0);
    s.copied_at = -10.0;
    s.export_banner_open = false;
    s.delete_confirm_open = false;
    s.toast_kind = 0;
    s.toast_timer = kui::ProToastTimer {};
    s.started_at = -1.0;
    s.page_width = 720.0;
    s.last_vp_w = 0.0;
    s.events.resize(0);
}

fn new(id: const u8[:] = "settings-privacy") -> SettingsPrivacyScreen {
    var s = SettingsPrivacyScreen {};
    init_screen(s, id);
    s
}

// --- Builders ---

fn with_privacy(s: SettingsPrivacyScreen, privacy: PrivacyValues) -> SettingsPrivacyScreen {
    var out = s;
    out.values = privacy;
    out
}

fn with_workspace(s: SettingsPrivacyScreen, ws: const u8[:]) -> SettingsPrivacyScreen {
    var out = s;
    out.workspace = buf64(ws);
    out
}

fn with_user(s: SettingsPrivacyScreen, u: SettingsPrivacyUser) -> SettingsPrivacyScreen {
    var out = s;
    out.user = u;
    out
}

fn with_loading(s: SettingsPrivacyScreen, loading: bool) -> SettingsPrivacyScreen {
    var out = s;
    out.loading = loading;
    out
}

fn apply_empty(s: SettingsPrivacyScreen&, empty: bool) {
    s.empty = empty;
    if empty {
        let _ = s.values.sign_out_other_sessions();
        s.values.shared_chats.resize(0);
        s.copied_chat_id.resize(0);
        s.copied_at = -10.0;
    } else {
        if s.values.sessions.len <= 1 {
            s.values.sessions = default_sessions();
        }
        if s.values.shared_chats.len == 0 {
            s.values.shared_chats = default_shared_chats();
        }
    }
}

fn with_empty(s: SettingsPrivacyScreen, empty: bool) -> SettingsPrivacyScreen {
    var out = s;
    out.apply_empty(empty);
    out
}

fn with_standalone(s: SettingsPrivacyScreen, standalone: bool) -> SettingsPrivacyScreen {
    var out = s;
    out.standalone = standalone;
    out
}

// --- Queries & Runtime Mutators (1:1 Rust Parity) ---

fn workspace(s: const SettingsPrivacyScreen&) -> const u8[:] {
    s.workspace
}

fn user(s: const SettingsPrivacyScreen&) -> const SettingsPrivacyUser& {
    s.user
}

fn privacy(s: const SettingsPrivacyScreen&) -> const PrivacyValues& {
    s.values
}

fn is_loading(s: const SettingsPrivacyScreen&) -> bool {
    s.loading
}

fn set_loading(s: SettingsPrivacyScreen&, loading: bool) {
    s.loading = loading;
}

fn is_empty(s: const SettingsPrivacyScreen&) -> bool {
    s.empty
}

fn set_empty(s: SettingsPrivacyScreen&, empty: bool) {
    s.apply_empty(empty);
}

fn active_scope(s: const SettingsPrivacyScreen&) -> SharedChatScope {
    s.active_scope
}

fn set_active_scope(s: SettingsPrivacyScreen&, scope: SharedChatScope) {
    s.active_scope = scope;
}

fn is_cookies_open(s: const SettingsPrivacyScreen&) -> bool {
    s.cookies_open
}

fn toggle_cookies_open(s: SettingsPrivacyScreen&) {
    s.cookies_open = !s.cookies_open;
}

fn is_export_banner_open(s: const SettingsPrivacyScreen&) -> bool {
    s.export_banner_open
}

fn is_delete_confirm_open(s: const SettingsPrivacyScreen&) -> bool {
    s.delete_confirm_open
}

fn copied_chat(s: const SettingsPrivacyScreen&) -> const u8[:] {
    s.copied_chat_id
}

fn emit(s: SettingsPrivacyScreen&, ev: SettingsPrivacyEvent) {
    if s.events.len >= 8 {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const SettingsPrivacyScreen&) -> const SettingsPrivacyEvent[:] {
    s.events
}

fn clear_events(s: SettingsPrivacyScreen&) {
    s.events.resize(0);
}

fn show_toast_kind(s: SettingsPrivacyScreen&, kind: i64) {
    s.toast_kind = kind;
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn emit_saved(s: SettingsPrivacyScreen&, toast_kind: i64) {
    s.show_toast_kind(toast_kind);
    s.emit(SettingsPrivacyEvent.Save { values: s.values });
}

fn toggle_ad_measurement(s: SettingsPrivacyScreen&) {
    s.values.ad_measurement = !s.values.ad_measurement;
    s.emit_saved(if s.values.ad_measurement { 1 } else { 2 });
}

fn toggle_product_analytics(s: SettingsPrivacyScreen&) {
    s.values.product_analytics = !s.values.product_analytics;
    s.emit_saved(if s.values.product_analytics { 3 } else { 4 });
}

fn toggle_model_training(s: SettingsPrivacyScreen&) {
    s.values.model_training = !s.values.model_training;
    s.emit_saved(if s.values.model_training { 5 } else { 6 });
}

fn toggle_functional_cookies(s: SettingsPrivacyScreen&) {
    s.values.cookies.functional = !s.values.cookies.functional;
    s.emit_saved(7);
}

fn toggle_performance_cookies(s: SettingsPrivacyScreen&) {
    s.values.cookies.performance = !s.values.cookies.performance;
    s.emit_saved(7);
}

fn toggle_product_emails(s: SettingsPrivacyScreen&) {
    s.values.product_emails = !s.values.product_emails;
    s.emit_saved(if s.values.product_emails { 8 } else { 9 });
}

fn sign_out_session(s: SettingsPrivacyScreen&, id: const u8[:]) -> bool {
    if s.values.sign_out_session(id) {
        s.emit_saved(10);
        return true;
    }
    false
}

fn sign_out_others(s: SettingsPrivacyScreen&) -> i64 {
    let count = s.values.sign_out_other_sessions();
    if count > 0 {
        s.emit_saved(11);
    }
    count
}

fn copy_shared_link(s: SettingsPrivacyScreen&, id: const u8[:], ui: kui_ui::Ui&) -> bool {
    var url_buf: u8[..128] = [];
    var found = false;
    for i in 0..s.values.shared_chats.len {
        if s.values.shared_chats[i].id == id {
            url_buf = s.values.shared_chats[i].url;
            found = true;
            break;
        }
    }
    if !found { return false; }
    let _ = kui::clipboard_write(ui, url_buf);
    s.copied_chat_id = buf48(id);
    s.copied_at = kui_ui::now_secs();
    s.show_toast_kind(12);
    true
}

fn stop_sharing_chat(s: SettingsPrivacyScreen&, id: const u8[:]) -> bool {
    if s.values.stop_sharing_chat(id) {
        if s.copied_chat_id == id {
            s.copied_chat_id.resize(0);
            s.copied_at = -10.0;
        }
        s.emit_saved(13);
        return true;
    }
    false
}

fn request_export(s: SettingsPrivacyScreen&) {
    s.export_banner_open = true;
    s.show_toast_kind(14);
    s.emit(SettingsPrivacyEvent.Export);
}

fn dismiss_export_banner(s: SettingsPrivacyScreen&) {
    s.export_banner_open = false;
}

fn open_delete_confirm(s: SettingsPrivacyScreen&) {
    s.delete_confirm_open = true;
}

fn cancel_delete_confirm(s: SettingsPrivacyScreen&) {
    s.delete_confirm_open = false;
}

fn confirm_delete_chats(s: SettingsPrivacyScreen&) {
    s.delete_confirm_open = false;
    s.values.shared_chats.resize(0);
    s.copied_chat_id.resize(0);
    s.copied_at = -10.0;
    s.show_toast_kind(15);
    s.emit(SettingsPrivacyEvent.DeleteChats);
    s.emit(SettingsPrivacyEvent.Save { values: s.values });
}

fn open_privacy_policy(s: SettingsPrivacyScreen&) {
    s.show_toast_kind(16);
    s.emit(SettingsPrivacyEvent.OpenPrivacyPolicy);
}

// --- Localized Toast Text & Button Helpers ---

fn toast_message(ui: const kui_ui::Ui&, kind: i64) -> const u8[:] {
    if kind == 1 { return kui::tr(ui, "Ad measurement enabled", "已开启广告归因测量"); }
    if kind == 2 { return kui::tr(ui, "Ad measurement disabled", "已关闭广告归因测量"); }
    if kind == 3 { return kui::tr(ui, "Product analytics enabled", "已开启产品使用统计"); }
    if kind == 4 { return kui::tr(ui, "Product analytics disabled", "已关闭产品使用统计"); }
    if kind == 5 { return kui::tr(ui, "Model training enabled", "已允许脱敏对话用于模型改进"); }
    if kind == 6 { return kui::tr(ui, "Model training disabled", "已禁止使用对话训练模型"); }
    if kind == 7 { return kui::tr(ui, "Cookie preferences saved", "Cookie 偏好已保存"); }
    if kind == 8 { return kui::tr(ui, "Subscribed to product updates", "已订阅产品更新邮件"); }
    if kind == 9 { return kui::tr(ui, "Unsubscribed from product updates", "已退订产品更新邮件"); }
    if kind == 10 { return kui::tr(ui, "Session signed out", "已退出该设备登录"); }
    if kind == 11 { return kui::tr(ui, "Signed out other devices", "已退出其他所有设备"); }
    if kind == 12 { return kui::tr(ui, "Link copied to clipboard", "链接已复制到剪贴板"); }
    if kind == 13 { return kui::tr(ui, "Shared link revoked", "已停止共享并使链接失效"); }
    if kind == 14 {
        return kui::tr(
            ui,
            "Preparing export archive – we'll email your download link",
            "正在打包导出归档，完成后将发送下载链接至你的邮箱",
        );
    }
    if kind == 15 { return kui::tr(ui, "All chats deleted", "已删除全部对话记录"); }
    if kind == 16 { return kui::tr(ui, "Opening privacy policy…", "正在打开隐私政策…"); }
    ""
}

fn sp_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label_txt: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    small: bool,
    full_w: bool = false,
) -> kui_ui::El {
    let p = kui::pro_palette();
    let height_px: f32 = if small { 28.0 } else { 32.0 };
    let pad_x: f32 = if small { 9.0 } else { 12.0 };
    let fs: f32 = if small { 12.5 } else { 13.0 };
    let isz: f32 = if small { 13.0 } else { 14.0 };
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
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(label_txt)
        .tab_index(0)
        .h(height_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus);
    if full_w {
        btn = btn.w_full();
    }
    if bc.a > 0.001 {
        btn = btn.border_1().border_color(bc);
    }
    if has_icon {
        btn = btn.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    btn.child(kui_ui::text_el(ui, label_txt).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

// --- Frame Input Processing ---

fn update(s: SettingsPrivacyScreen&, ui: kui_ui::Ui&, base: u64) {
    let now = kui_ui::now_secs();
    if s.started_at < 0.0 {
        s.started_at = now;
    }

    // Expire "Copied" state after 1.8s regardless of reduced_motion.
    if s.copied_chat_id.len > 0 && (now - s.copied_at) > 1.8 {
        s.copied_chat_id.resize(0);
        s.copied_at = -10.0;
    }

    let shell_overlay_open = !s.standalone && (
        s.shell.cmd_open
        || s.shell.ws_menu_open
        || s.shell.user_menu_open
        || s.shell.mobile_side_open
    );

    if s.loading {
        return;
    }

    // Data & cookies buttons
    if ui.was_clicked(key(base, "privacy-policy-link")) {
        s.open_privacy_policy();
    }
    if ui.was_clicked(key(base, "manage-cookies-btn")) {
        s.toggle_cookies_open();
    }

    // Product emails toggle button
    if ui.was_clicked(key(base, "product-emails-btn")) {
        s.toggle_product_emails();
    }

    // Active sessions actions
    if ui.was_clicked(key(base, "sign-out-others-btn")) {
        let _ = s.sign_out_others();
    }
    var clicked_sess: u8[..48] = [];
    for i in 0..s.values.sessions.len {
        if !s.values.sessions[i].current {
            let so_eid = key_pair(base, "signout-", s.values.sessions[i].id);
            if ui.was_clicked(so_eid) {
                clicked_sess = s.values.sessions[i].id;
                break;
            }
        }
    }
    if clicked_sess.len > 0 {
        let _ = s.sign_out_session(clicked_sess);
    }

    // Shared chats tabs & empty CTA
    if ui.was_clicked(key(base, "tab-workspace")) {
        s.set_active_scope(SharedChatScope.Workspace);
    }
    if ui.was_clicked(key(base, "tab-public")) {
        s.set_active_scope(SharedChatScope.Public);
    }
    if ui.was_clicked(key(base, "open-chats-cta")) {
        s.emit(SettingsPrivacyEvent.Navigate { label: buf64("Chats") });
    }

    // Shared chat row Copy / Stop sharing actions
    var clicked_copy: u8[..48] = [];
    var clicked_stop: u8[..48] = [];
    for i in 0..s.values.shared_chats.len {
        let cid = s.values.shared_chats[i].id;
        if ui.was_clicked(key_pair(base, "copy-chat-", cid)) {
            clicked_copy = cid;
            break;
        }
        if ui.was_clicked(key_pair(base, "stop-chat-", cid)) {
            clicked_stop = cid;
            break;
        }
    }
    if clicked_copy.len > 0 {
        let _ = s.copy_shared_link(clicked_copy, ui);
    }
    if clicked_stop.len > 0 {
        let _ = s.stop_sharing_chat(clicked_stop);
    }

    // Danger zone actions
    if ui.was_clicked(key(base, "export-data-btn")) {
        s.request_export();
    }
    if ui.was_clicked(key(base, "dismiss-export-banner-btn")) {
        s.dismiss_export_banner();
    }
    if ui.was_clicked(key(base, "delete-all-chats-btn")) {
        if s.delete_confirm_open {
            s.cancel_delete_confirm();
        } else {
            s.open_delete_confirm();
        }
    }
    if ui.was_clicked(key(base, "cancel-delete-chats-btn")) {
        s.cancel_delete_confirm();
    }
    if ui.was_clicked(key(base, "confirm-delete-chats-btn")) {
        s.confirm_delete_chats();
    }

    // Priority Escape chain: delete_confirm_open -> export_banner_open -> cookies_open
    if !shell_overlay_open {
        var esc_pressed = false;
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown && ui.event_key_name(ev) == "Escape" {
                esc_pressed = true;
                break;
            }
        }
        if esc_pressed {
            if s.delete_confirm_open {
                s.cancel_delete_confirm();
            } else if s.export_banner_open {
                s.dismiss_export_banner();
            } else if s.cookies_open {
                s.toggle_cookies_open();
            }
        }
    }
}

// --- Loading Skeleton Sub-Builders (Extracted Helpers) ---

fn render_skel_data_row(
    ui: kui_ui::Ui&,
    idx: i64,
    narrow: bool,
    page_w: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let p_off: f32 = phase + idx * 0.08;
    let max_text_w: f32 = max(100.0, page_w - 156.0);
    let title_w: f32 = min(max_text_w, 124.0 + idx * 18.0);
    let desc_w: f32 = min(max_text_w, 236.0 - idx * 14.0);
    let right_bar = if idx == 3 {
        kui::pro_skeleton_bar_shimmer(ui, 98.0, 28.0, 6.0, p_off + 0.05)
    } else {
        kui::pro_skeleton_bar_shimmer(ui, 34.0, 20.0, 10.0, p_off + 0.05)
    };
    var row = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(10.0)
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(24.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, title_w, 12.0, 4.0, p_off))
                .child(kui::pro_skeleton_bar_shimmer(ui, desc_w, 10.0, 4.0, p_off + 0.03))
        )
        .child(right_bar);
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_skel_session_row(
    ui: kui_ui::Ui&,
    idx: i64,
    narrow: bool,
    page_w: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let p_off: f32 = phase + 0.46 + idx * 0.07;
    let max_text_w: f32 = max(100.0, page_w - 190.0);
    let right_bar = if idx == 0 {
        kui::pro_skeleton_bar_shimmer(ui, 66.0, 20.0, 10.0, p_off + 0.06)
    } else {
        kui::pro_skeleton_bar_shimmer(ui, 64.0, 28.0, 6.0, p_off + 0.06)
    };
    var row = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(10.0)
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 32.0, 32.0, 9.0, p_off))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, min(max_text_w, 132.0), 12.0, 4.0, p_off + 0.02))
                        .child(kui::pro_skeleton_bar_shimmer(ui, min(max_text_w, 206.0), 10.0, 4.0, p_off + 0.04))
                )
        )
        .child(right_bar);
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_skel_chat_row(
    ui: kui_ui::Ui&,
    idx: i64,
    narrow: bool,
    page_w: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let p_off: f32 = phase + 0.74 + idx * 0.08;
    let max_text_w: f32 = max(96.0, page_w - 200.0);
    var row = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(10.0)
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 28.0, 28.0, 8.0, p_off))
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, min(max_text_w, 176.0), 12.0, 4.0, p_off + 0.02))
                        .child(kui::pro_skeleton_bar_shimmer(ui, min(max_text_w, 132.0), 10.0, 4.0, p_off + 0.04))
                )
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 30.0 } else { 82.0 }, 28.0, 6.0, p_off + 0.06));
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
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
    var data_skel = kui_ui::div(ui)
        .mt(12.0)
        .w_full()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for idx in 0..4 {
        data_skel = data_skel.child(render_skel_data_row(ui, idx, narrow, page_w, phase, p));
    }

    var sess_skel = kui_ui::div(ui)
        .mt(12.0)
        .w_full()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for idx in 0..3 {
        sess_skel = sess_skel.child(render_skel_session_row(ui, idx, narrow, page_w, phase, p));
    }

    var chats_skel = kui_ui::div(ui)
        .mt(8.0)
        .w_full()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for idx in 0..2 {
        chats_skel = chats_skel.child(render_skel_chat_row(ui, idx, narrow, page_w, phase, p));
    }

    let email_sub_w: f32 = min(248.0, max(110.0, page_w - 156.0));

    kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .max_w(760.0)
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Privacy", "隐私"))
                .text_size(24.0)
                .line_height(32.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Decide what you share and where you're signed in.", "管理你共享的数据与已登录的设备。"))
                .mt(4.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.text)
        )
        // Data and cookies skeleton
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .w_full()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Data and cookies", "数据与 Cookie"))
                        .text_size(14.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong)
                )
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Changes apply on all your devices. Your chats and files are never shared with ad partners.",
                            "更改将同步到你的所有设备。你的对话与文件绝不会共享给广告合作方。",
                        ),
                    )
                    .mt(2.0)
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(p.muted)
                )
                .child(data_skel)
        )
        // Emails skeleton
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .w_full()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Emails", "邮件订阅"))
                        .text_size(14.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong)
                )
                .child(
                    kui_ui::div(ui)
                        .mt(12.0)
                        .w_full()
                        .rounded(12.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line)
                        .min_h(60.0)
                        .py_pad(10.0)
                        .pl(if narrow { 14.0 } else { 16.0 })
                        .pr(if narrow { 14.0 } else { 12.0 })
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(16.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(6.0)
                                .child(kui::pro_skeleton_bar_shimmer(ui, 112.0, 12.0, 4.0, phase + 0.34))
                                .child(kui::pro_skeleton_bar_shimmer(ui, email_sub_w, 10.0, 4.0, phase + 0.38))
                        )
                        .child(kui::pro_skeleton_bar_shimmer(ui, 76.0, 28.0, 6.0, phase + 0.42))
                )
        )
        // Active sessions skeleton
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .w_full()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Active sessions", "活跃会话"))
                        .text_size(14.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong)
                )
                .child(sess_skel)
        )
        // Shared chats skeleton (counts hidden while loading)
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .w_full()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Shared chats", "已共享对话"))
                        .text_size(14.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong)
                )
                .child(
                    kui_ui::div(ui)
                        .mt(12.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, min(214.0, max(140.0, page_w - 48.0)), 28.0, 8.0, phase + 0.70))
                )
                .child(chats_skel)
        )
}

// --- Dynamic Row & Card Sub-Builders (Extracted Helpers) ---

fn render_session_row(
    ui: kui_ui::Ui&,
    base: u64,
    sess: const PrivacySession&,
    idx: i64,
    narrow: bool,
    tile_bg: kgpui::Hsla,
    btn_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    var title_row = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, sess.name)
                .text_size(13.0)
                .line_height(20.0)
                .font_medium()
                .text_color(p.strong)
        );
    if sess.current {
        title_row = title_row.child(
            kui_ui::div(ui)
                .px_pad(7.0)
                .py_pad(1.0)
                .rounded_full()
                .bg(p.green_soft)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "This device", "当前设备"))
                        .text_size(11.0)
                        .line_height(16.0)
                        .font_medium()
                        .text_color(p.green_ink)
                        .whitespace_nowrap()
                )
        );
    }

    var row = kui_ui::div(ui)
        .id_u64(key_pair(base, "session-row-", sess.id))
        .min_h(60.0)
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
                        .size(32.0)
                        .flex_none()
                        .rounded(9.0)
                        .bg(tile_bg)
                        .border_1()
                        .border_color(p.line_strong)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(render_device_icon(ui, sess.device, 16.0, p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(title_row)
                        .child(
                            kui_ui::text_el(ui, sess.meta)
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted)
                        )
                )
        );

    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }

    if !sess.current {
        let so_eid = key_pair(base, "signout-", sess.id);
        let sign_out_aria = str(kui::tr(ui, "Sign out", "退出登录"), " ", sess.name);
        row = row.child(
            kui_ui::div(ui)
                .id_u64(so_eid)
                .role(kgpui::Role.Button)
                .aria_label(sign_out_aria)
                .tab_index(0)
                .flex_none()
                .h(28.0)
                .px_pad(10.0)
                .rounded(6.0)
                .bg(btn_bg)
                .hover_bg(p.hover)
                .border_1()
                .border_color(p.line_strong)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Sign out", "退出"))
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        );
    }
    row
}

fn render_scope_tab(
    ui: kui_ui::Ui&,
    tab_eid: u64,
    scope: SharedChatScope,
    count: i64,
    active: bool,
    pill_ready: bool,
    active_pill_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let count_bg = if active {
        if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { p.chip }
    } else {
        p.chip_hover
    };
    let lbl = scope.label_tr(ui);
    var tab = kui_ui::div(ui)
        .id_u64(tab_eid)
        .role(kgpui::Role.Tab)
        .aria_label(lbl)
        .selected(active)
        .tab_index(0)
        .relative()
        .h(24.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(if active && !pill_ready { active_pill_bg } else { kgpui::transparent_black() })
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, lbl)
                .text_size(12.0)
                .font_medium()
                .text_color(if active { p.ink } else { p.text })
                .whitespace_nowrap()
        )
        .child(
            kui_ui::div(ui)
                .min_w(15.0)
                .h(15.0)
                .px_pad(3.5)
                .rounded(4.0)
                .bg(count_bg)
                .flex_row()
                .items_center()
                .justify_center()
                .child(
                    kui_ui::text_el(ui, str(count))
                        .text_size(10.5)
                        .text_color(if active { p.ink } else { p.text })
                        .whitespace_nowrap()
                )
        );
    if !active {
        tab = tab.hover_bg(p.hover);
    } else if !pill_ready {
        tab = tab.border_1().border_color(p.line);
    }
    tab
}

fn render_empty_shared_chats(
    ui: kui_ui::Ui&,
    base: u64,
    active_scope: SharedChatScope,
    frame_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let empty_title = match active_scope {
        Workspace => kui::tr(ui, "No shared chats", "暂无共享对话"),
        Public => kui::tr(ui, "No public links", "暂无公开链接"),
    };
    let empty_cap = match active_scope {
        Workspace => kui::tr(
            ui,
            "Chats you share with members in your workspace appear here.",
            "与工作区成员通过链接共享的对话将显示在这里。",
        ),
        Public => kui::tr(
            ui,
            "Chats shared with anyone who has the link appear here.",
            "开启公开访问链接的对话将显示在这里。",
        ),
    };
    kui_ui::div(ui)
        .id_u64(key(base, "shared-empty-card"))
        .w_full()
        .mt(8.0)
        .rounded(12.0)
        .bg(frame_bg)
        .border_1()
        .border_color(p.line)
        .py_pad(48.0)
        .px_pad(24.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(10.0)
        .child(
            kui_ui::div(ui)
                .size(40.0)
                .flex_none()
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
            kui_ui::text_el(ui, empty_title)
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(
            kui_ui::text_el(ui, empty_cap)
                .max_w(320.0)
                .text_size(13.0)
                .line_height(19.0)
                .text_color(p.muted)
                .text_center()
        )
        .child(
            kui_ui::div(ui)
                .pt(4.0)
                .child(sp_btn(
                    ui,
                    key(base, "open-chats-cta"),
                    kui::tr(ui, "Open chats", "打开对话列表"),
                    false,
                    kui::ProIcon.Link,
                    kui::ProBtnStyle.Secondary,
                    true,
                ))
        )
}

fn render_shared_chat_row(
    ui: kui_ui::Ui&,
    base: u64,
    chat: const SharedChatLink&,
    shown_idx: i64,
    max_views: i64,
    is_copied: bool,
    narrow: bool,
    shell_overlay_open: bool,
    tile_bg: kgpui::Hsla,
    btn_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let row_eid = key_pair(base, "chat-row-", chat.id);
    let copy_eid = key_pair(base, "copy-chat-", chat.id);
    let stop_eid = key_pair(base, "stop-chat-", chat.id);
    let view_bar_id = key_pair(base, "chat-views-bar-", chat.id);

    let view_ratio = chat_view_ratio(chat.views, max_views);
    let copy_aria = str(kui::tr(ui, "Copy link to", "复制链接："), " ", chat.title);
    let stop_aria = str(kui::tr(ui, "Stop sharing", "停止共享："), " ", chat.title);

    var copy_btn = kui_ui::div(ui)
        .id_u64(copy_eid)
        .role(kgpui::Role.Button)
        .aria_label(copy_aria)
        .tab_index(0)
        .h(28.0)
        .rounded(6.0)
        .bg(btn_bg)
        .hover_bg(p.hover)
        .border_1()
        .border_color(p.line_strong)
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(5.0)
        .cursor_pointer()
        .child(if is_copied {
            kui::pro_svg(ui, CHECK_SVG, 14.0, 24.0, p.green_ink)
        } else {
            kui::pro_icon(ui, kui::ProIcon.Copy, 14.0, p.muted)
        });
    if narrow {
        copy_btn = copy_btn.w(30.0);
    } else {
        copy_btn = copy_btn.pl(8.0).pr(10.0).child(
            kui_ui::text_el(
                ui,
                if is_copied {
                    kui::tr(ui, "Copied", "已复制")
                } else {
                    kui::tr(ui, "Copy link", "复制链接")
                },
            )
            .text_size(12.5)
            .font_medium()
            .text_color(if is_copied { p.green_ink } else { p.ink })
            .whitespace_nowrap()
        );
    }

    // Hover-reveal revoke (×) button: opacity(0.0) unless row hovered or button focused.
    let row_b = ui.bounds_of(row_eid);
    let ptr_in_row = row_b.size.width > 0.0
        && row_b.size.height > 0.0
        && ui.mouse_pos.x >= row_b.origin.x
        && ui.mouse_pos.x <= row_b.origin.x + row_b.size.width
        && ui.mouse_pos.y >= row_b.origin.y
        && ui.mouse_pos.y <= row_b.origin.y + row_b.size.height;
    let row_hovered = !shell_overlay_open
        && (ui.is_hovered(row_eid) || ui.is_hovered(copy_eid) || ui.is_hovered(stop_eid) || ptr_in_row);
    let stop_revealed = row_hovered || ui.is_focused(stop_eid) || ui.is_focus_visible(stop_eid);

    let stop_btn = kui_ui::div(ui)
        .id_u64(stop_eid)
        .role(kgpui::Role.Button)
        .aria_label(stop_aria)
        .tab_index(0)
        .size(28.0)
        .flex_none()
        .rounded(7.0)
        .opacity(if stop_revealed { 1.0 } else { 0.0 })
        .hover_bg(p.hover)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted));

    var views_cluster = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(4.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Eye, 12.0, p.faint))
        .child(
            kui_ui::text_el(ui, str(chat.views, " ", kui::tr(ui, "views", "次浏览")))
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.muted)
                .whitespace_nowrap()
        );
    if !narrow {
        views_cluster = views_cluster.child(
            kui_ui::div(ui)
                .id_u64(key_pair(base, "chat-views-wrap-", chat.id))
                .w(38.0)
                .ml(2.0)
                .flex_none()
                .child(kui::pro_spring_bar_keyed(
                    ui,
                    view_bar_id,
                    view_ratio,
                    p.muted.opacity(0.75),
                    p.chip,
                    3.5,
                    2.0,
                ))
        );
    }

    var row = kui_ui::div(ui)
        .id_u64(row_eid)
        .min_h(60.0)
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
                        .child(kui::pro_svg(ui, CHAT_DOTS_SVG, 15.0, 24.0, p.muted))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, chat.title)
                                .truncate()
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong)
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .flex_wrap()
                                .items_center()
                                .gap(5.0)
                                .child(
                                    kui_ui::text_el(ui, chat.shared)
                                        .text_size(12.0)
                                        .line_height(16.0)
                                        .text_color(p.muted)
                                )
                                .child(
                                    kui_ui::text_el(ui, "·")
                                        .text_size(12.0)
                                        .line_height(16.0)
                                        .text_color(p.muted)
                                )
                                .child(views_cluster)
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(copy_btn)
                .child(stop_btn)
        );
    if shown_idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

// --- Main Page Renderer ---

fn render_page(s: SettingsPrivacyScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs();

    if s.copied_chat_id.len > 0 {
        if (now - s.copied_at) > 1.8 {
            s.copied_chat_id.resize(0);
            s.copied_at = -10.0;
        } else {
            // Keep ticking until 1.8s expiry fires, even under reduced_motion.
            ui.request_animation_frame();
        }
    }

    let elapsed: f32 = max(0.0, (now - s.started_at) as f32);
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
    let row_pl: f32 = if narrow { 14.0 } else { 16.0 };
    let row_pr: f32 = if narrow { 14.0 } else { 12.0 };
    let tile_bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
    let btn_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card };
    let active_pill_bg = if p.dark { kui_ui::rgb(0x2c2c2f) } else { p.card };

    let shell_overlay_open = !s.standalone && (
        s.shell.cmd_open
        || s.shell.ws_menu_open
        || s.shell.user_menu_open
        || s.shell.mobile_side_open
    );

    let body = if s.loading {
        render_loading_skeleton(ui, base, narrow, page_w, phase, p)
    } else {
        // 1. Data and cookies card
        let policy_eid = key(base, "privacy-policy-link");
        let policy_hov = ui.is_hovered(policy_eid);
        let policy_link = kui_ui::div(ui)
            .id_u64(policy_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Privacy policy", "隐私政策"))
            .tab_index(0)
            .flex_none()
            .flex_row()
            .items_center()
            .gap(2.0)
            .border_b_1()
            .border_color(if policy_hov { p.ink } else { p.line_strong })
            .focus_ring(p.focus)
            .cursor_pointer()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Privacy policy", "隐私政策"))
                    .text_size(12.0)
                    .line_height(16.0)
                    .text_color(p.ink)
                    .whitespace_nowrap()
            )
            .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 11.0, p.ink));

        // 3 monochrome capsule switches via pro_switch_aria (ZERO duplicate labels!)
        let ad_sw, ad_next = kui::pro_switch_aria(
            ui,
            str(s.id_str, "-ad-measurement-sw"),
            s.values.ad_measurement,
            kui::tr(ui, "Ad measurement", "广告归因测量"),
            34.0,
            20.0,
            false,
        );
        if ad_next != s.values.ad_measurement {
            s.toggle_ad_measurement();
        }

        let an_sw, an_next = kui::pro_switch_aria(
            ui,
            str(s.id_str, "-product-analytics-sw"),
            s.values.product_analytics,
            kui::tr(ui, "Product analytics", "产品使用分析"),
            34.0,
            20.0,
            false,
        );
        if an_next != s.values.product_analytics {
            s.toggle_product_analytics();
        }

        let tr_sw, tr_next = kui::pro_switch_aria(
            ui,
            str(s.id_str, "-model-training-sw"),
            s.values.model_training,
            kui::tr(ui, "Improve models with my chats", "允许使用我的对话改进模型"),
            34.0,
            20.0,
            false,
        );
        if tr_next != s.values.model_training {
            s.toggle_model_training();
        }

        var manage_cookies_btn = kui_ui::div(ui)
            .id_u64(key(base, "manage-cookies-btn"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Manage cookies", "管理 Cookie"))
            .expanded(s.cookies_open)
            .tab_index(0)
            .flex_none()
            .h(28.0)
            .px_pad(10.0)
            .rounded(6.0)
            .bg(btn_bg)
            .hover_bg(p.hover)
            .border_1()
            .border_color(if s.cookies_open { p.ink } else { p.line_strong })
            .focus_ring(p.focus)
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Manage cookies", "管理 Cookie"))
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            );
        if narrow {
            manage_cookies_btn = manage_cookies_btn.w_full();
        }

        let ad_desc_text = kui_ui::text_el(
            ui,
            kui::tr(
                ui,
                "Shares a hashed email and sign-up events with ad partners, so we can tell which ads work.",
                "向广告合作方共享哈希处理后的邮箱与注册事件，用于评估广告效果。",
            ),
        )
        .text_size(12.0)
        .line_height(16.0)
        .text_color(p.muted);

        let ad_desc_wrap = if narrow {
            kui_ui::div(ui)
                .w_full()
                .min_w_0()
                .flex_col()
                .items_start()
                .gap(4.0)
                .child(ad_desc_text.w_full())
                .child(policy_link)
        } else {
            kui_ui::div(ui)
                .w_full()
                .min_w_0()
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(4.0)
                .child(ad_desc_text)
                .child(policy_link)
        };

        var cookies_row_text = kui_ui::div(ui)
            .min_w_0()
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Cookies on this browser", "此浏览器的 Cookie"))
                    .text_size(13.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Choose which cookies this device may keep", "选择当前设备允许保留的 Cookie 类别"))
                    .text_size(12.0)
                    .line_height(16.0)
                    .text_color(p.muted)
            );
        cookies_row_text = if narrow { cookies_row_text.w_full() } else { cookies_row_text.flex_1() };

        var cookies_row = kui_ui::div(ui)
            .id_u64(key(base, "row-cookies"))
            .min_h(60.0)
            .py_pad(if narrow { 12.0 } else { 10.0 })
            .pl(row_pl)
            .pr(row_pr)
            .border_t_1()
            .border_color(p.line)
            .child(cookies_row_text)
            .child(manage_cookies_btn);
        cookies_row = if narrow {
            cookies_row.flex_col().items_stretch().gap(10.0)
        } else {
            cookies_row.flex_row().items_center().justify_between().gap(24.0)
        };

        var data_card = kui_ui::div(ui)
            .id_u64(key(base, "data-card"))
            .w_full()
            .mt(12.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            // Row 1: Ad measurement
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "row-ad-measurement"))
                    .min_h(60.0)
                    .py_pad(10.0)
                    .pl(row_pl)
                    .pr(row_pr)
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
                                kui_ui::text_el(ui, kui::tr(ui, "Ad measurement", "广告归因测量"))
                                    .text_size(13.0)
                                    .line_height(20.0)
                                    .font_medium()
                                    .text_color(p.strong)
                            )
                            .child(ad_desc_wrap)
                    )
                    .child(ad_sw)
            )
            // Row 2: Product analytics
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "row-product-analytics"))
                    .min_h(60.0)
                    .py_pad(10.0)
                    .pl(row_pl)
                    .pr(row_pr)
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
                                kui_ui::text_el(ui, kui::tr(ui, "Product analytics", "产品使用分析"))
                                    .text_size(13.0)
                                    .line_height(20.0)
                                    .font_medium()
                                    .text_color(p.strong)
                            )
                            .child(
                                kui_ui::text_el(
                                    ui,
                                    kui::tr(
                                        ui,
                                        "Counts which features you use – never what you type. Works without cookies.",
                                        "仅统计功能使用频次——绝不记录输入内容，无需 Cookie 即可运行。",
                                    ),
                                )
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted)
                            )
                    )
                    .child(an_sw)
            )
            // Row 3: Improve models with my chats
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "row-model-training"))
                    .min_h(60.0)
                    .py_pad(10.0)
                    .pl(row_pl)
                    .pr(row_pr)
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
                                kui_ui::text_el(ui, kui::tr(ui, "Improve models with my chats", "允许使用我的对话改进模型"))
                                    .text_size(13.0)
                                    .line_height(20.0)
                                    .font_medium()
                                    .text_color(p.strong)
                            )
                            .child(
                                kui_ui::text_el(
                                    ui,
                                    kui::tr(
                                        ui,
                                        "Lets anonymised chats help train future models. Off by default; workspace chats are never used.",
                                        "允许脱敏后的个人对话用于训练未来模型。默认关闭；工作区对话绝不会被使用。",
                                    ),
                                )
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted)
                            )
                    )
                    .child(tr_sw)
            )
            // Row 4: Cookies on this browser
            .child(cookies_row);

        // Fold 1: Browser cookies drawer
        let cookies_fold_amt = kui::pro_phase(ui, key(base, "cookies-drawer-phase"), s.cookies_open, 0.24, 0.18);
        if cookies_fold_amt > 0.001 {
            let cf_sw, cf_next = kui::pro_switch_aria(
                ui,
                str(s.id_str, "-cookie-func-sw"),
                s.values.cookies.functional,
                kui::tr(ui, "Functional preferences", "功能偏好 Cookie"),
                34.0,
                20.0,
                false,
            );
            if s.cookies_open && cf_next != s.values.cookies.functional {
                s.toggle_functional_cookies();
            }

            let cp_sw, cp_next = kui::pro_switch_aria(
                ui,
                str(s.id_str, "-cookie-perf-sw"),
                s.values.cookies.performance,
                kui::tr(ui, "Performance & crash reports", "性能与异常诊断"),
                34.0,
                20.0,
                false,
            );
            if s.cookies_open && cp_next != s.values.cookies.performance {
                s.toggle_performance_cookies();
            }

            let cookies_drawer = kui_ui::div(ui)
                .w_full()
                .pl(row_pl)
                .pr(row_pr)
                .pb(12.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .py_pad(4.0)
                        .px_pad(14.0)
                        .rounded(10.0)
                        .bg(frame_bg)
                        .border_1()
                        .border_color(p.line)
                        .flex_col()
                        .child(
                            kui_ui::div(ui)
                                .min_h(52.0)
                                .py_pad(8.0)
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .gap(16.0)
                                .child(
                                    kui_ui::div(ui)
                                        .flex_1()
                                        .min_w_0()
                                        .flex_col()
                                        .child(
                                            kui_ui::text_el(ui, kui::tr(ui, "Essential cookies", "必要 Cookie"))
                                                .text_size(13.0)
                                                .font_medium()
                                                .text_color(p.strong)
                                        )
                                        .child(
                                            kui_ui::text_el(
                                                ui,
                                                kui::tr(
                                                    ui,
                                                    "Sign-in session, security tokens and workspace routing",
                                                    "维持登录状态、安全令牌与工作区路由所必需",
                                                ),
                                            )
                                            .text_size(12.0)
                                            .text_color(p.muted)
                                        )
                                )
                                .child(
                                    kui_ui::text_el(ui, kui::tr(ui, "Always on", "始终启用"))
                                        .flex_none()
                                        .text_size(12.0)
                                        .text_color(p.faint)
                                        .whitespace_nowrap()
                                )
                        )
                        .child(
                            kui_ui::div(ui)
                                .min_h(52.0)
                                .py_pad(8.0)
                                .border_t_1()
                                .border_color(p.line)
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .gap(16.0)
                                .child(
                                    kui_ui::div(ui)
                                        .flex_1()
                                        .min_w_0()
                                        .flex_col()
                                        .child(
                                            kui_ui::text_el(ui, kui::tr(ui, "Functional preferences", "功能偏好 Cookie"))
                                                .text_size(13.0)
                                                .font_medium()
                                                .text_color(p.strong)
                                        )
                                        .child(
                                            kui_ui::text_el(
                                                ui,
                                                kui::tr(
                                                    ui,
                                                    "Remembers theme, sidebar width and draft layout",
                                                    "记住主题模式、侧边栏宽度与本地布局状态",
                                                ),
                                            )
                                            .text_size(12.0)
                                            .text_color(p.muted)
                                        )
                                )
                                .child(cf_sw)
                        )
                        .child(
                            kui_ui::div(ui)
                                .min_h(52.0)
                                .py_pad(8.0)
                                .border_t_1()
                                .border_color(p.line)
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .gap(16.0)
                                .child(
                                    kui_ui::div(ui)
                                        .flex_1()
                                        .min_w_0()
                                        .flex_col()
                                        .child(
                                            kui_ui::text_el(ui, kui::tr(ui, "Performance & crash reports", "性能与异常诊断"))
                                                .text_size(13.0)
                                                .font_medium()
                                                .text_color(p.strong)
                                        )
                                        .child(
                                            kui_ui::text_el(
                                                ui,
                                                kui::tr(
                                                    ui,
                                                    "Anonymous page load timings and renderer diagnostics",
                                                    "脱敏页面加载耗时与渲染器异常诊断",
                                                ),
                                            )
                                            .text_size(12.0)
                                            .text_color(p.muted)
                                        )
                                )
                                .child(cp_sw)
                        )
                );

            data_card = data_card.child(kui::pro_fold(
                ui,
                key(base, "cookies-drawer-fold"),
                cookies_fold_amt,
                182.0,
                cookies_drawer,
            ));
        }

        // Telemetry & cookie footprint bar (computed AFTER switch clicks!)
        let enabled_controls = s.values.enabled_optional_controls();
        let footprint_ratio: f32 = enabled_controls / 5.0;
        let footprint_label = str(
            kui::tr(ui, "Optional telemetry & cookies enabled", "已启用的可选数据与 Cookie"),
            ": ",
            enabled_controls,
            "/5",
        );

        data_card = data_card.child(
            kui_ui::div(ui)
                .py_pad(9.0)
                .pl(row_pl)
                .pr(row_pr)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(16.0)
                .child(
                    kui_ui::text_el(ui, footprint_label)
                        .text_size(11.5)
                        .line_height(16.0)
                        .text_color(p.faint)
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "footprint-bar-wrap"))
                        .w(if narrow { 80.0 } else { 112.0 })
                        .flex_none()
                        .child(kui::pro_spring_bar_keyed(
                            ui,
                            key(base, "privacy-footprint-bar"),
                            footprint_ratio,
                            p.ink.opacity(0.65),
                            p.chip,
                            4.0,
                            2.0,
                        ))
                )
        );

        // 2. Emails card
        let email_btn = if s.values.product_emails {
            sp_btn(
                ui,
                key(base, "product-emails-btn"),
                kui::tr(ui, "Subscribed", "已订阅"),
                true,
                kui::ProIcon.Check,
                kui::ProBtnStyle.Secondary,
                true,
                narrow,
            )
        } else {
            sp_btn(
                ui,
                key(base, "product-emails-btn"),
                kui::tr(ui, "Subscribe", "订阅"),
                false,
                kui::ProIcon.Check,
                kui::ProBtnStyle.Primary,
                true,
                narrow,
            )
        };

        var emails_text = kui_ui::div(ui)
            .min_w_0()
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Product updates", "产品动态更新"))
                    .text_size(13.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Occasional emails about new features and tips – never more than one a month.",
                        "不定期发送新功能与使用技巧邮件——每月不超过一封。",
                    ),
                )
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.muted)
            );
        emails_text = if narrow { emails_text.w_full() } else { emails_text.flex_1() };

        var emails_card = kui_ui::div(ui)
            .id_u64(key(base, "emails-card"))
            .w_full()
            .mt(12.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .min_h(60.0)
            .py_pad(if narrow { 12.0 } else { 10.0 })
            .pl(row_pl)
            .pr(row_pr)
            .child(emails_text)
            .child(email_btn);
        emails_card = if narrow {
            emails_card.flex_col().items_stretch().gap(10.0)
        } else {
            emails_card.flex_row().items_center().justify_between().gap(24.0)
        };

        // 3. Active sessions section
        let other_sessions = s.values.other_session_count();
        let so_others_amt = kui::pro_phase(ui, key(base, "sign-out-others-pres"), other_sessions > 0, 0.20, 0.16);

        var sessions_hdr_text = kui_ui::div(ui)
            .min_w_0()
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Active sessions", "活跃会话"))
                    .text_size(14.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Devices signed in to your account. Sign out any you don't recognise.",
                        "当前登录你账号的设备列表。如发现未知设备可立即退出。",
                    ),
                )
                .mt(2.0)
                .max_w(620.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.muted)
            );
        sessions_hdr_text = if narrow { sessions_hdr_text.w_full() } else { sessions_hdr_text.flex_1() };

        var sessions_hdr = kui_ui::div(ui)
            .id_u64(key(base, "sessions-hdr"))
            .w_full()
            .child(sessions_hdr_text);
        sessions_hdr = if narrow {
            sessions_hdr.flex_col().items_start().gap(10.0)
        } else {
            sessions_hdr.flex_row().items_end().justify_between().gap(24.0)
        };

        if so_others_amt > 0.001 {
            let so_others_btn = kui_ui::div(ui)
                .id_u64(key(base, "sign-out-others-btn"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Sign out others", "退出其他设备"))
                .tab_index(0)
                .flex_none()
                .h(28.0)
                .pl(8.0)
                .pr(10.0)
                .rounded(6.0)
                .bg(btn_bg)
                .hover_bg(p.hover)
                .border_1()
                .border_color(p.line_strong)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui::pro_svg(ui, SIGN_OUT_SVG, 14.0, 24.0, p.muted))
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Sign out others", "退出其他设备"))
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap()
                );
            sessions_hdr = sessions_hdr.child(
                kui_ui::div(ui)
                    .flex_none()
                    .opacity(so_others_amt)
                    .child(so_others_btn)
            );
        }

        var sessions_card = kui_ui::div(ui)
            .id_u64(key(base, "sessions-card"))
            .w_full()
            .mt(12.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col();
        for idx in 0..s.values.sessions.len {
            sessions_card = sessions_card.child(render_session_row(
                ui,
                base,
                s.values.sessions[idx],
                idx,
                narrow,
                tile_bg,
                btn_bg,
                p,
            ));
        }
        let sessions_body = kui::pro_view_transition(
            ui,
            key(base, "sessions-vtx"),
            s.values.sessions.len,
            sessions_card,
        );

        // 4. Shared chats section
        let ws_count = s.values.shared_count(SharedChatScope.Workspace);
        let pub_count = s.values.shared_count(SharedChatScope.Public);
        let ws_active = s.active_scope == SharedChatScope.Workspace;
        let pub_active = s.active_scope == SharedChatScope.Public;

        let scope_surface_id = key(base, "shared-scope-surface");
        let ws_tab_eid = key(base, "tab-workspace");
        let pub_tab_eid = key(base, "tab-public");
        let active_tab_eid = if ws_active { ws_tab_eid } else { pub_tab_eid };
        let scope_pill_ready = ui.bounds_of(scope_surface_id).size.width >= 1.0
            && ui.bounds_of(active_tab_eid).size.height >= 1.0;

        let ws_tab = render_scope_tab(
            ui,
            ws_tab_eid,
            SharedChatScope.Workspace,
            ws_count,
            ws_active,
            scope_pill_ready,
            active_pill_bg,
            p,
        );
        let pub_tab = render_scope_tab(
            ui,
            pub_tab_eid,
            SharedChatScope.Public,
            pub_count,
            pub_active,
            scope_pill_ready,
            active_pill_bg,
            p,
        );

        let tabs_bar = kui_ui::div(ui)
            .mt(12.0)
            .flex_row()
            .child(
                kui_ui::div(ui)
                    .id_u64(scope_surface_id)
                    .role(kgpui::Role.TabList)
                    .aria_label(kui::tr(ui, "Shared chats", "已共享对话"))
                    .relative()
                    .p(2.0)
                    .rounded(8.0)
                    .bg(p.chip)
                    .flex_row()
                    .items_center()
                    .gap(2.0)
                    .child(kui::pro_pill_indicator(
                        ui,
                        scope_surface_id,
                        active_tab_eid,
                        6.0,
                        active_pill_bg,
                        p.line,
                        !p.dark,
                    ))
                    .child(ws_tab)
                    .child(pub_tab)
            );

        let visible_count = if ws_active { ws_count } else { pub_count };
        let max_views = s.values.compute_max_views();
        let shared_inner = if visible_count == 0 {
            render_empty_shared_chats(ui, base, s.active_scope, frame_bg, p)
        } else {
            var chat_card = kui_ui::div(ui)
                .id_u64(key(base, "shared-chats-card"))
                .w_full()
                .mt(8.0)
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col();
            var shown_idx: i64 = 0;
            for ci in 0..s.values.shared_chats.len {
                if s.values.shared_chats[ci].scope == s.active_scope {
                    let is_copied = s.copied_chat_id.len > 0 && s.copied_chat_id == s.values.shared_chats[ci].id;
                    chat_card = chat_card.child(render_shared_chat_row(
                        ui,
                        base,
                        s.values.shared_chats[ci],
                        shown_idx,
                        max_views,
                        is_copied,
                        narrow,
                        shell_overlay_open,
                        tile_bg,
                        btn_bg,
                        p,
                    ));
                    shown_idx += 1;
                }
            }
            chat_card
        };

        let shared_vtx_key: i64 = (if ws_active { 1 } else { 2 }) * 100 + visible_count;
        let shared_content = kui::pro_view_transition(
            ui,
            key(base, "shared-chats-vtx"),
            shared_vtx_key,
            shared_inner,
        );

        // 5. Danger zone section
        let export_btn = sp_btn(
            ui,
            key(base, "export-data-btn"),
            kui::tr(ui, "Export", "导出"),
            true,
            kui::ProIcon.Download,
            kui::ProBtnStyle.Secondary,
            true,
            narrow,
        );

        var delete_trigger_btn = kui_ui::div(ui)
            .id_u64(key(base, "delete-all-chats-btn"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Delete all chats", "删除全部对话"))
            .tab_index(0)
            .flex_none()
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
                kui_ui::text_el(ui, kui::tr(ui, "Delete all chats", "删除全部对话"))
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.red)
                    .whitespace_nowrap()
            )
            .child(kui::pro_icon(ui, kui::ProIcon.Trash, 14.0, p.red));
        if narrow {
            delete_trigger_btn = delete_trigger_btn.w_full();
        }

        var export_text = kui_ui::div(ui)
            .min_w_0()
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Export my data", "导出我的数据"))
                    .text_size(13.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Every chat and file you own, as a ZIP of Markdown and JSON",
                        "将你拥有的全部对话与文件打包为 Markdown 与 JSON 格式的 ZIP 归档",
                    ),
                )
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.muted)
            );
        export_text = if narrow { export_text.w_full() } else { export_text.flex_1() };

        var export_row = kui_ui::div(ui)
            .id_u64(key(base, "row-export"))
            .min_h(60.0)
            .py_pad(if narrow { 12.0 } else { 10.0 })
            .pl(row_pl)
            .pr(row_pr)
            .child(export_text)
            .child(export_btn);
        export_row = if narrow {
            export_row.flex_col().items_stretch().gap(10.0)
        } else {
            export_row.flex_row().items_center().justify_between().gap(24.0)
        };

        var delete_text = kui_ui::div(ui)
            .min_w_0()
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Delete all chats", "删除全部对话"))
                    .text_size(13.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Removes every chat you started, shared ones included. Files and agents stay.",
                        "清空移除你发起的全部对话（含共享链接），文件与智能体不受影响。",
                    ),
                )
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.muted)
            );
        delete_text = if narrow { delete_text.w_full() } else { delete_text.flex_1() };

        var delete_row = kui_ui::div(ui)
            .id_u64(key(base, "row-delete"))
            .min_h(60.0)
            .py_pad(if narrow { 12.0 } else { 10.0 })
            .pl(row_pl)
            .pr(row_pr)
            .border_t_1()
            .border_color(p.line)
            .child(delete_text)
            .child(delete_trigger_btn);
        delete_row = if narrow {
            delete_row.flex_col().items_stretch().gap(10.0)
        } else {
            delete_row.flex_row().items_center().justify_between().gap(24.0)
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
            .child(export_row);

        // Fold 2: Export requested banner
        let export_fold_amt = kui::pro_phase(ui, key(base, "export-banner-phase"), s.export_banner_open, 0.22, 0.16);
        if export_fold_amt > 0.001 {
            let export_email: const u8[:] = if s.user.email.len > 0 { s.user.email } else { "alex@acme.com" };
            let banner_msg = str(
                kui::tr(
                    ui,
                    "Archive requested — a ZIP download link will be sent to ",
                    "已提交导出请求——ZIP 下载链接将发送至 ",
                ),
                export_email,
            );
            let export_banner_row = kui_ui::div(ui)
                .w_full()
                .py_pad(10.0)
                .pl(row_pl)
                .pr(row_pr)
                .border_t_1()
                .border_color(p.line)
                .bg(frame_bg)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.green_ink))
                        .child(
                            kui_ui::text_el(ui, banner_msg)
                                .flex_1()
                                .min_w_0()
                                .truncate()
                                .text_size(12.0)
                                .line_height(18.0)
                                .text_color(p.text)
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "dismiss-export-banner-btn"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Dismiss", "关闭"))
                        .tab_index(0)
                        .flex_none()
                        .h(24.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Dismiss", "关闭"))
                                .text_size(12.0)
                                .text_color(p.muted)
                                .whitespace_nowrap()
                        )
                );
            danger_card = danger_card.child(kui::pro_fold(
                ui,
                key(base, "export-banner-fold"),
                export_fold_amt,
                44.0,
                export_banner_row,
            ));
        }

        danger_card = danger_card.child(delete_row);

        // Fold 3: Delete all chats confirmation row
        let delete_fold_amt = kui::pro_phase(ui, key(base, "delete-chats-phase"), s.delete_confirm_open, 0.22, 0.16);
        if delete_fold_amt > 0.001 {
            let confirm_solid_btn = kui_ui::div(ui)
                .id_u64(key(base, "confirm-delete-chats-btn"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Confirm delete all chats", "确认不可恢复删除全部对话"))
                .tab_index(0)
                .flex_none()
                .h(28.0)
                .px_pad(12.0)
                .rounded(7.0)
                .bg(p.red)
                .hover_bg(p.red.opacity(0.88))
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Delete forever", "确认删除"))
                        .text_size(12.5)
                        .font_medium()
                        .text_color(kui_ui::rgb(0xffffff))
                        .whitespace_nowrap()
                );

            var del_msg = kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Delete every chat you started? Shared links break immediately and cannot be undone.",
                    "确定删除你发起的所有对话吗？所有共享链接将立即失效且无法撤销。",
                ),
            )
            .min_w_0()
            .text_size(12.5)
            .line_height(18.0)
            .text_color(p.ink);
            del_msg = if narrow { del_msg.w_full() } else { del_msg.flex_1() };

            var delete_confirm_row = kui_ui::div(ui)
                .w_full()
                .pt(12.0)
                .pb(14.0)
                .pl(row_pl)
                .pr(row_pr)
                .border_t_1()
                .border_color(p.line)
                .child(del_msg)
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(sp_btn(
                            ui,
                            key(base, "cancel-delete-chats-btn"),
                            kui::tr(ui, "Cancel", "取消"),
                            false,
                            kui::ProIcon.Close,
                            kui::ProBtnStyle.Secondary,
                            true,
                        ))
                        .child(confirm_solid_btn)
                );
            delete_confirm_row = if narrow {
                delete_confirm_row.flex_col().items_stretch().gap(10.0)
            } else {
                delete_confirm_row.flex_row().items_center().justify_between().gap(16.0)
            };

            danger_card = danger_card.child(kui::pro_fold(
                ui,
                key(base, "delete-chats-fold"),
                delete_fold_amt,
                if narrow { 98.0 } else { 62.0 },
                delete_confirm_row,
            ));
        }

        // Complete Ready Page Column (max_w 760, mt 36 section rhythm)
        kui_ui::div(ui)
            .w_full()
            .max_w(760.0)
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Privacy", "隐私"))
                    .text_size(24.0)
                    .line_height(32.0)
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Decide what you share and where you're signed in.", "管理你共享的数据与已登录的设备。"))
                    .mt(4.0)
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(p.text)
            )
            // Section 1: Data and cookies
            .child(
                kui_ui::div(ui)
                    .mt(36.0)
                    .w_full()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Data and cookies", "数据与 Cookie"))
                            .text_size(14.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong)
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "Changes apply on all your devices. Your chats and files are never shared with ad partners.",
                                "更改将同步到你的所有设备。你的对话与文件绝不会共享给广告合作方。",
                            ),
                        )
                        .mt(2.0)
                        .max_w(620.0)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.muted)
                    )
                    .child(data_card)
            )
            // Section 2: Emails
            .child(
                kui_ui::div(ui)
                    .mt(36.0)
                    .w_full()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Emails", "邮件订阅"))
                            .text_size(14.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong)
                    )
                    .child(emails_card)
            )
            // Section 3: Active sessions
            .child(
                kui_ui::div(ui)
                    .mt(36.0)
                    .w_full()
                    .flex_col()
                    .child(sessions_hdr)
                    .child(sessions_body)
            )
            // Section 4: Shared chats
            .child(
                kui_ui::div(ui)
                    .mt(36.0)
                    .w_full()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Shared chats", "已共享对话"))
                            .text_size(14.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong)
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(
                                ui,
                                "Every chat you've shared by link. Stopping a share breaks the link at once.",
                                "你通过链接共享的所有对话。停止共享后链接将立即失效。",
                            ),
                        )
                        .mt(2.0)
                        .max_w(620.0)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.muted)
                    )
                    .child(tabs_bar)
                    .child(shared_content)
            )
            // Section 5: Danger zone
            .child(
                kui_ui::div(ui)
                    .mt(36.0)
                    .w_full()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Danger zone", "危险操作"))
                            .text_size(14.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong)
                    )
                    .child(danger_card)
            )
    };

    var page = kui_ui::div(ui)
        .id_u64(key(base, "page-root"))
        .relative()
        .size_full()
        .bg(p.panel)
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .id_u64(key(base, "scroll"))
                .size_full()
                .overflow_y_scroll()
                .pt(46.0)
                .pb(56.0)
                .px_pad(pad_x)
                .flex_col()
                .items_center()
                .child(
                    kui::pro_view_transition(
                        ui,
                        key(base, "privacy-body-vtx"),
                        if s.loading { 1 } else { 2 },
                        body,
                    )
                    .items_center()
                )
        );

    // Auto-dismissing bottom-right dark toast pill with hover pause
    if s.toast_kind != 0 {
        let tmsg = toast_message(ui, s.toast_kind);
        page = page.child(kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, tmsg));
    }

    page
}

// --- Top-Level Screen Render (Full AppShell Settings Preset + Standalone Mode) ---

fn render(s: SettingsPrivacyScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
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

    // Exact Settings sidebar groups & icons matching settings_privacy.rs:363-397 & reference screenshot:
    // Personal (Profile, Preferences, Notifications, Privacy) + Workspace (General=Settings, Members, Models=Building, Security, Billing)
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
        s.emit(SettingsPrivacyEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    } else if s.shell.last_event == kui::AppShellEvent.Back {
        s.emit(SettingsPrivacyEvent.Navigate { label: buf64("Back to app") });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: SettingsPrivacyScreen[16] = [SettingsPrivacyScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("settings-privacy:preview") {
        init_screen(s, "settings-privacy");
    }
    s.render(ui)
}
