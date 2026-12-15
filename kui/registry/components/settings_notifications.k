// SettingsNotifications — Personal notification preferences screen with daily digest,
// send-time picker, weekly usage report, per-event delivery channel filters & anchored
// floating comboboxes, bulk "Notify on" menu, loading skeleton, empty restore-defaults state,
// and overnight quiet hours inside AppShell (Settings preset) or standalone mode.
// Faithful 1:1 pure-K source-to-source port of KUI registry/src/components/settings_notifications.rs.

namespace kui_settings_notifications;

import std;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.flyout;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const SUN_SVG: const u8[:] = "<path d=\"M17 12C17 14.7614 14.7614 17 12 17C9.23858 17 7 14.7614 7 12C7 9.23858 9.23858 7 12 7C14.7614 7 17 9.23858 17 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M12 2V3.5M12 20.5V22M19.0708 19.0713L18.0101 18.0106M5.98926 5.98926L4.9286 4.9286M22 12H20.5M3.5 12H2M19.0713 4.92871L18.0106 5.98937M5.98975 18.0107L4.92909 19.0714\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"/>";
const MOON_SVG: const u8[:] = "<path d=\"M20.5 14.469C19.3635 15.0768 18.0654 15.4199 16.687 15.4199C12.2097 15.4199 8.58014 11.7903 8.58014 7.31299C8.58014 5.9346 8.92324 4.63647 9.53101 3.5C5.76818 4.56898 3 8.03198 3 12.1429C3 17.0345 6.96548 21 11.8571 21C15.968 21 19.431 18.2318 20.5 14.469Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const MOBILE_SVG: const u8[:] = "<path d=\"M13.5 2H10.5C8.14298 2 6.96447 2 6.23223 2.73223C5.5 3.46447 5.5 4.64298 5.5 7V17C5.5 19.357 5.5 20.5355 6.23223 21.2678C6.96447 22 8.14298 22 10.5 22H13.5C15.857 22 17.0355 22 17.7678 21.2678C18.5 20.5355 18.5 19.357 18.5 17V7C18.5 4.64298 18.5 3.46447 17.7678 2.73223C17.0355 2 15.857 2 13.5 2Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.125 19H12M12.25 19C12.25 19.1381 12.1381 19.25 12 19.25C11.8619 19.25 11.75 19.1381 11.75 19C11.75 18.8619 11.8619 18.75 12 18.75C12.1381 18.75 12.25 18.8619 12.25 19Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const CHECK_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.1\"/>";

const DIGEST_TIMES: (const u8[:])[7] = [
    "07:00", "08:00", "09:00", "10:00", "12:00", "17:00", "18:00",
];
const QUIET_FROM_TIMES: (const u8[:])[5] = ["20:00", "21:00", "22:00", "23:00", "00:00"];
const QUIET_TO_TIMES: (const u8[:])[5] = ["06:00", "07:00", "08:00", "09:00", "10:00"];

// --- Fixed-Buffer & ElementId Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn filter_tab_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "notif-filt"), idx)
}

fn type_trig_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "type-ch"), idx)
}

fn type_row_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "type-row"), idx)
}

fn opt_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "menu-opt"), idx)
}

fn digest_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-digest-sw"))
}

fn weekly_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-weekly-report-sw"))
}

fn quiet_switch_eid(id_str: const u8[:]) -> u64 {
    kui_ui::eid_hash(str(id_str, "-quiet-hours-sw"))
}

fn utf8_clip(s: const u8[:], cap: i64) -> i64 {
    var n = min(s.len, cap);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    n
}

fn buf16(s: const u8[:]) -> u8[..16] {
    var out: u8[..16] = [];
    let n = utf8_clip(s, 16);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf48(s: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    let n = utf8_clip(s, 48);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf64(s: const u8[:]) -> u8[..64] {
    var out: u8[..64] = [];
    let n = utf8_clip(s, 64);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf96(s: const u8[:]) -> u8[..96] {
    var out: u8[..96] = [];
    let n = utf8_clip(s, 96);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf128(s: const u8[:]) -> u8[..128] {
    var out: u8[..128] = [];
    let n = utf8_clip(s, 128);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf192(s: const u8[:]) -> u8[..192] {
    var out: u8[..192] = [];
    let n = utf8_clip(s, 192);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn point_in_bounds(b: kui_ui::Bounds, pt: kgpui::Point) -> bool {
    b.size.width > 0.0
        && b.size.height > 0.0
        && pt.x >= b.origin.x
        && pt.x <= b.origin.x + b.size.width
        && pt.y >= b.origin.y
        && pt.y <= b.origin.y + b.size.height
}

// --- Public Data Model & Events (1:1 Rust Parity) ---

// Delivery channel selected for an event category in SettingsNotificationsScreen.
enum NotificationChannel {
    Both,
    Email,
    Mobile,
    Inbox,
}

const ALL: NotificationChannel[4] = [
    NotificationChannel.Both,
    NotificationChannel.Email,
    NotificationChannel.Mobile,
    NotificationChannel.Inbox,
];

fn channel_all() -> NotificationChannel[4] {
    ALL
}

// Canonical English label for this channel.
fn label(ch: NotificationChannel) -> const u8[:] {
    match ch {
        Both => "Email and mobile",
        Email => "Email",
        Mobile => "Mobile",
        Inbox => "Inbox only",
    }
}

fn label_zh(ch: NotificationChannel) -> const u8[:] {
    match ch {
        Both => "邮件与移动端",
        Email => "邮件",
        Mobile => "移动端",
        Inbox => "仅收件箱",
    }
}

// Localized label matching the active UI language.
fn label_tr(ch: NotificationChannel, ui: const kui_ui::Ui&) -> const u8[:] {
    kui::tr(ui, ch.label(), ch.label_zh())
}

// Short localized description shown inside bulk channel menus.
fn desc_tr(ch: NotificationChannel, ui: const kui_ui::Ui&) -> const u8[:] {
    match ch {
        Both => kui::tr(ui, "Email and mobile push", "邮件与移动推送"),
        Email => kui::tr(ui, "Email only, plus inbox", "仅发邮件并保留收件箱"),
        Mobile => kui::tr(ui, "Push alert only, plus inbox", "仅移动推送并保留收件箱"),
        Inbox => kui::tr(ui, "Silent in your inbox", "静默保存在收件箱"),
    }
}

fn channel_index(ch: NotificationChannel) -> i64 {
    match ch {
        Both => 0,
        Email => 1,
        Mobile => 2,
        Inbox => 3,
    }
}

fn channel_at(idx: i64) -> NotificationChannel {
    if idx == 1 { return NotificationChannel.Email; }
    if idx == 2 { return NotificationChannel.Mobile; }
    if idx == 3 { return NotificationChannel.Inbox; }
    NotificationChannel.Both
}

fn render_channel_icon(ch: NotificationChannel, ui: kui_ui::Ui&, side: f32, color: kgpui::Hsla) -> kui_ui::El {
    match ch {
        Both => kui::pro_icon(ui, kui::ProIcon.Bell, side, color),
        Email => kui::pro_icon(ui, kui::ProIcon.Mail, side, color),
        Mobile => kui_ui::svg_el(ui, MOBILE_SVG, side, 24.0, color),
        Inbox => kui::pro_icon(ui, kui::ProIcon.Inbox, side, color),
    }
}

// Delivery preference for a single notification category.
struct NotificationTypePref {
    id: u8[..48] = [],
    title: u8[..96] = [],
    note: u8[..192] = [],
    channel: NotificationChannel = NotificationChannel.Both,
}

fn type_pref_new(
    id: const u8[:],
    title: const u8[:],
    note: const u8[:],
    channel: NotificationChannel,
) -> NotificationTypePref {
    NotificationTypePref {
        id: buf48(id),
        title: buf96(title),
        note: buf192(note),
        channel: channel,
    }
}

// Night-time quiet-hours schedule holding mobile push notifications until morning.
struct QuietHours {
    enabled: bool = false,
    from: u8[..16] = [],
    to: u8[..16] = [],
}

fn quiet_hours_default() -> QuietHours {
    QuietHours {
        enabled: false,
        from: buf16("22:00"),
        to: buf16("08:00"),
    }
}

fn quiet_hours_new(enabled: bool, from: const u8[:], to: const u8[:]) -> QuietHours {
    QuietHours {
        enabled: enabled,
        from: buf16(from),
        to: buf16(to),
    }
}

// Parse hour from 24-hour "HH:MM" string and return true outside 06:00..18:00 (1:1 with Rust `time_is_night`).
fn time_is_night(hhmm: const u8[:]) -> bool {
    var colon_idx: i64 = hhmm.len;
    for i in 0..hhmm.len {
        if hhmm[i] == ':' {
            colon_idx = i;
            break;
        }
    }
    var lo: i64 = 0;
    var hi: i64 = colon_idx;
    while lo < hi && (hhmm[lo] == ' ' || hhmm[lo] == '\t' || hhmm[lo] == '\r' || hhmm[lo] == '\n') {
        lo += 1;
    }
    while hi > lo && (hhmm[hi - 1] == ' ' || hhmm[hi - 1] == '\t' || hhmm[hi - 1] == '\r' || hhmm[hi - 1] == '\n') {
        hi -= 1;
    }
    var hour: i64 = 8;
    if lo < hi {
        var acc: i64 = 0;
        var valid = true;
        for i in lo..hi {
            let b = hhmm[i];
            if b >= '0' && b <= '9' {
                acc = acc * 10 + (b - '0');
                if acc > 9999 {
                    valid = false;
                    break;
                }
            } else {
                valid = false;
                break;
            }
        }
        if valid {
            hour = acc;
        }
    }
    hour < 6 || hour >= 18
}

fn render_time_glyph(hhmm: const u8[:], ui: kui_ui::Ui&, side: f32, color: kgpui::Hsla) -> kui_ui::El {
    if time_is_night(hhmm) {
        kui_ui::svg_el(ui, MOON_SVG, side, 24.0, color)
    } else {
        kui_ui::svg_el(ui, SUN_SVG, side, 24.0, color)
    }
}

// Complete personal notification settings managed by SettingsNotificationsScreen.
struct NotificationValues {
    digest_enabled: bool = true,
    digest_time: u8[..16] = [],
    timezone: u8[..64] = [],
    weekly_report: bool = false,
    types: NotificationTypePref[..16] = [],
    quiet_hours: QuietHours = QuietHours {},
}

// Return the 8 canonical notification categories from the KUI Pro reference.
fn default_types() -> NotificationTypePref[..16] {
    var list: NotificationTypePref[..16] = [];
    list.push(type_pref_new(
        "mentions",
        "Mentions",
        "Someone mentions you in a chat or a file",
        NotificationChannel.Both,
    ));
    list.push(type_pref_new(
        "replies",
        "Replies",
        "Answers to your comments",
        NotificationChannel.Both,
    ));
    list.push(type_pref_new(
        "approvals",
        "Approvals",
        "An agent waits for your OK before it acts",
        NotificationChannel.Both,
    ));
    list.push(type_pref_new(
        "finished-runs",
        "Finished runs",
        "An agent you started is done",
        NotificationChannel.Mobile,
    ));
    list.push(type_pref_new(
        "failed-runs",
        "Failed runs",
        "A run stopped with an error or ran out of budget",
        NotificationChannel.Both,
    ));
    list.push(type_pref_new(
        "shared",
        "Shared with you",
        "Chats, folders and agents others share",
        NotificationChannel.Email,
    ));
    list.push(type_pref_new(
        "access-requests",
        "Access requests",
        "People asking to join a folder or agent you own",
        NotificationChannel.Email,
    ));
    list.push(type_pref_new(
        "usage-limits",
        "Usage limits",
        "Your plan reaches 80% and 100% of its credits",
        NotificationChannel.Email,
    ));
    list
}

fn notifications_default() -> NotificationValues {
    NotificationValues {
        digest_enabled: true,
        digest_time: buf16("08:00"),
        timezone: buf64("Europe/Vienna"),
        weekly_report: false,
        types: default_types(),
        quiet_hours: quiet_hours_default(),
    }
}

// Look up the configured NotificationChannel for a notification type `id`.
fn channel_for(vals: const NotificationValues&, id: const u8[:]) -> NotificationChannel, bool {
    for i in 0..vals.types.len {
        if vals.types[i].id == id {
            return vals.types[i].channel, true;
        }
    }
    return NotificationChannel.Both, false;
}

// Update the NotificationChannel for a single type `id`; returns true when changed.
fn set_type_channel(vals: NotificationValues&, id: const u8[:], channel: NotificationChannel) -> bool {
    for i in 0..vals.types.len {
        if vals.types[i].id == id {
            if vals.types[i].channel != channel {
                vals.types[i].channel = channel;
                return true;
            }
            return false;
        }
    }
    false
}

// Set every notification type to `channel` at once; returns true if any row changed.
fn set_all_channels(vals: NotificationValues&, channel: NotificationChannel) -> bool {
    var changed = false;
    for i in 0..vals.types.len {
        if vals.types[i].channel != channel {
            vals.types[i].channel = channel;
            changed = true;
        }
    }
    changed
}

// Account identity displayed at the bottom of the settings sidebar.
struct SettingsNotificationsUser {
    name: u8[..128] = [],
    email: u8[..128] = [],
}

fn user_default() -> SettingsNotificationsUser {
    SettingsNotificationsUser {
        name: buf128("Alex Morgan"),
        email: buf128("alex@acme.com"),
    }
}

fn user_new(name: const u8[:], email: const u8[:]) -> SettingsNotificationsUser {
    SettingsNotificationsUser {
        name: buf128(name),
        email: buf128(email),
    }
}

// Events emitted by SettingsNotificationsScreen.
enum SettingsNotificationsEvent {
    Save { values: NotificationValues },
    Navigate { label: u8[..64] },
}

// --- Internal Menu & Filter Types ---

enum OpenMenuKind {
    None,
    DigestTime,
    NotifyAll,
    TypeChannel,
    QuietFrom,
    QuietTo,
}

struct OpenMenu {
    kind: OpenMenuKind = OpenMenuKind.None,
    row_idx: i64 = 0,
}

fn menu_none() -> OpenMenu {
    OpenMenu { kind: OpenMenuKind.None, row_idx: 0 }
}

fn menu_digest() -> OpenMenu {
    OpenMenu { kind: OpenMenuKind.DigestTime, row_idx: 0 }
}

fn menu_notify_all() -> OpenMenu {
    OpenMenu { kind: OpenMenuKind.NotifyAll, row_idx: 0 }
}

fn menu_type_channel(idx: i64) -> OpenMenu {
    OpenMenu { kind: OpenMenuKind.TypeChannel, row_idx: idx }
}

fn menu_quiet_from() -> OpenMenu {
    OpenMenu { kind: OpenMenuKind.QuietFrom, row_idx: 0 }
}

fn menu_quiet_to() -> OpenMenu {
    OpenMenu { kind: OpenMenuKind.QuietTo, row_idx: 0 }
}

fn menu_eq(a: OpenMenu, b: OpenMenu) -> bool {
    a.kind == b.kind && (a.kind != OpenMenuKind.TypeChannel || a.row_idx == b.row_idx)
}

fn menu_key_id(m: OpenMenu) -> i64 {
    match m.kind {
        None => 0,
        DigestTime => 1,
        NotifyAll => 2,
        QuietFrom => 3,
        QuietTo => 4,
        TypeChannel => 100 + m.row_idx,
    }
}

fn menu_len(m: OpenMenu) -> i64 {
    match m.kind {
        None => 0,
        DigestTime => 7,
        NotifyAll => 4,
        TypeChannel => 4,
        QuietFrom => 5,
        QuietTo => 5,
    }
}

enum ChannelFilter {
    All,
    Email,
    Mobile,
    Inbox,
}

const FILTER_ALL: ChannelFilter[4] = [
    ChannelFilter.All,
    ChannelFilter.Email,
    ChannelFilter.Mobile,
    ChannelFilter.Inbox,
];

fn filter_index(f: ChannelFilter) -> i64 {
    match f {
        All => 0,
        Email => 1,
        Mobile => 2,
        Inbox => 3,
    }
}

fn filter_label_tr(f: ChannelFilter, ui: const kui_ui::Ui&) -> const u8[:] {
    match f {
        All => kui::tr(ui, "All", "全部"),
        Email => kui::tr(ui, "Email", "邮件"),
        Mobile => kui::tr(ui, "Mobile", "移动端"),
        Inbox => kui::tr(ui, "Inbox only", "仅收件箱"),
    }
}

fn filter_matches(f: ChannelFilter, ch: NotificationChannel) -> bool {
    match f {
        All => true,
        Email => ch == NotificationChannel.Both || ch == NotificationChannel.Email,
        Mobile => ch == NotificationChannel.Both || ch == NotificationChannel.Mobile,
        Inbox => ch == NotificationChannel.Inbox,
    }
}

fn localized_type_title(item: const NotificationTypePref&, ui: const kui_ui::Ui&) -> const u8[:] {
    if item.id == "mentions" { return kui::tr(ui, "Mentions", "提及我的"); }
    if item.id == "replies" { return kui::tr(ui, "Replies", "评论回复"); }
    if item.id == "approvals" { return kui::tr(ui, "Approvals", "待审批操作"); }
    if item.id == "finished-runs" { return kui::tr(ui, "Finished runs", "运行已完成"); }
    if item.id == "failed-runs" { return kui::tr(ui, "Failed runs", "运行失败"); }
    if item.id == "shared" { return kui::tr(ui, "Shared with you", "与我共享"); }
    if item.id == "access-requests" { return kui::tr(ui, "Access requests", "访问权限申请"); }
    if item.id == "usage-limits" { return kui::tr(ui, "Usage limits", "用量阈值提醒"); }
    item.title
}

fn localized_type_note(item: const NotificationTypePref&, ui: const kui_ui::Ui&) -> const u8[:] {
    if item.id == "mentions" { return kui::tr(ui, "Someone mentions you in a chat or a file", "有人在对话或文件中提及你"); }
    if item.id == "replies" { return kui::tr(ui, "Answers to your comments", "针对你评论的回复"); }
    if item.id == "approvals" { return kui::tr(ui, "An agent waits for your OK before it acts", "智能体执行敏感动作前等待你的批准"); }
    if item.id == "finished-runs" { return kui::tr(ui, "An agent you started is done", "你启动的智能体任务已完成"); }
    if item.id == "failed-runs" { return kui::tr(ui, "A run stopped with an error or ran out of budget", "任务因错误中止或超出预算上限"); }
    if item.id == "shared" { return kui::tr(ui, "Chats, folders and agents others share", "他人分享给你的对话、文件夹与智能体"); }
    if item.id == "access-requests" { return kui::tr(ui, "People asking to join a folder or agent you own", "成员请求加入你拥有的文件夹或智能体"); }
    if item.id == "usage-limits" { return kui::tr(ui, "Your plan reaches 80% and 100% of its credits", "套餐额度达到 80% 与 100% 时提醒"); }
    item.note
}

// --- Screen State & Builders (1:1 Rust Parity) ---

// Personal notification settings screen (`settings-notifications`).
struct SettingsNotificationsScreen {
    id_str: const u8[:] = "settings-notifications",
    shell: kui::AppShell = kui::AppShell {
        id_str: "settings-notifications-shell",
        preset: kui::AppShellPreset.Settings,
        active_nav: 2,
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
    user: SettingsNotificationsUser = SettingsNotificationsUser {},
    values: NotificationValues = NotificationValues {},
    open_menu: OpenMenu = OpenMenu {},
    last_menu: OpenMenu = OpenMenu {},
    menu_highlight: i64 = 0,
    channel_filter: ChannelFilter = ChannelFilter.All,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    started_at: f64 = -1.0,
    page_width: f32 = 720.0,
    last_vp_w: f32 = 0.0,
    events: SettingsNotificationsEvent[..12] = [],
}

fn init_screen(s: SettingsNotificationsScreen&, id: const u8[:]) {
    s.id_str = id;
    s.shell = kui::app_shell_with_active(
        kui::app_shell_with_preset(
            kui::app_shell_new("settings-notifications-shell", kui::AppShellLayout.Inset),
            kui::AppShellPreset.Settings,
        ),
        2,
    );
    s.standalone = false;
    s.loading = false;
    s.empty = false;
    s.workspace = buf64("Acme");
    s.user = user_default();
    s.values = notifications_default();
    s.open_menu = menu_none();
    s.last_menu = menu_none();
    s.menu_highlight = 0;
    s.channel_filter = ChannelFilter.All;
    s.toast_msg.resize(0);
    s.toast_timer = kui::ProToastTimer {};
    s.started_at = -1.0;
    s.page_width = 720.0;
    s.last_vp_w = 0.0;
    s.events.resize(0);
}

fn new(id: const u8[:] = "settings-notifications") -> SettingsNotificationsScreen {
    var s = SettingsNotificationsScreen {};
    init_screen(s, id);
    s
}

// Builders
fn with_notifications(s: SettingsNotificationsScreen, notifications: NotificationValues) -> SettingsNotificationsScreen {
    var out = s;
    out.values = notifications;
    out
}

fn with_workspace(s: SettingsNotificationsScreen, workspace: const u8[:]) -> SettingsNotificationsScreen {
    var out = s;
    out.workspace = buf64(workspace);
    out
}

fn with_user(s: SettingsNotificationsScreen, u: SettingsNotificationsUser) -> SettingsNotificationsScreen {
    var out = s;
    out.user = u;
    out
}

fn with_loading(s: SettingsNotificationsScreen, loading: bool) -> SettingsNotificationsScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_empty(s: SettingsNotificationsScreen, empty: bool) -> SettingsNotificationsScreen {
    var out = s;
    out.empty = empty;
    if empty {
        out.values.types.resize(0);
    }
    out
}

fn with_standalone(s: SettingsNotificationsScreen, standalone: bool) -> SettingsNotificationsScreen {
    var out = s;
    out.standalone = standalone;
    out
}

// Queries
fn workspace(s: const SettingsNotificationsScreen&) -> const u8[:] {
    s.workspace
}

fn user(s: const SettingsNotificationsScreen&) -> const SettingsNotificationsUser& {
    s.user
}

fn notifications(s: const SettingsNotificationsScreen&) -> const NotificationValues& {
    s.values
}

fn is_loading(s: const SettingsNotificationsScreen&) -> bool {
    s.loading
}

fn is_empty(s: const SettingsNotificationsScreen&) -> bool {
    s.empty || s.values.types.len == 0
}

fn events(s: const SettingsNotificationsScreen&) -> const SettingsNotificationsEvent[:] {
    s.events
}

fn clear_events(s: SettingsNotificationsScreen&) {
    s.events.resize(0);
}

// Runtime mutators & event emission
fn emit(s: SettingsNotificationsScreen&, ev: SettingsNotificationsEvent) {
    if s.events.len >= 12 {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn emit_saved(s: SettingsNotificationsScreen&, msg: const u8[:]) {
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
    s.emit(SettingsNotificationsEvent.Save { values: s.values });
}

fn set_loading(s: SettingsNotificationsScreen&, loading: bool) {
    if s.loading != loading {
        s.loading = loading;
        s.open_menu = menu_none();
    }
}

fn set_empty(s: SettingsNotificationsScreen&, empty: bool) {
    s.empty = empty;
    s.open_menu = menu_none();
    if empty {
        s.values.types.resize(0);
    } else if s.values.types.len == 0 {
        s.values.types = default_types();
    }
}

fn reset_defaults(s: SettingsNotificationsScreen&, chinese: bool = false) {
    s.empty = false;
    s.open_menu = menu_none();
    s.values = notifications_default();
    s.emit_saved(if chinese { "已恢复默认通知设置" } else { "Notification defaults restored" });
}

fn toggle_digest(s: SettingsNotificationsScreen&, chinese: bool = false) {
    s.values.digest_enabled = !s.values.digest_enabled;
    s.open_menu = menu_none();
    let msg = if s.values.digest_enabled {
        if chinese { "已开启每日摘要" } else { "Daily digest turned on" }
    } else {
        if chinese { "已关闭每日摘要" } else { "Daily digest turned off" }
    };
    s.emit_saved(msg);
}

fn set_digest_time(s: SettingsNotificationsScreen&, time: const u8[:], chinese: bool = false) {
    s.open_menu = menu_none();
    if s.values.digest_time != time {
        s.values.digest_time = buf16(time);
        s.emit_saved(if chinese { "摘要发送时间已更新" } else { "Digest time updated" });
    }
}

fn toggle_weekly_report(s: SettingsNotificationsScreen&, chinese: bool = false) {
    s.values.weekly_report = !s.values.weekly_report;
    let msg = if s.values.weekly_report {
        if chinese { "已开启每周用量报告" } else { "Weekly usage report enabled" }
    } else {
        if chinese { "已关闭每周用量报告" } else { "Weekly usage report disabled" }
    };
    s.emit_saved(msg);
}

fn set_channel(
    s: SettingsNotificationsScreen&,
    id: const u8[:],
    channel: NotificationChannel,
    chinese: bool = false,
) -> bool {
    s.open_menu = menu_none();
    if s.values.set_type_channel(id, channel) {
        s.emit_saved(if chinese { "通知渠道已更新" } else { "Notification channel updated" });
        return true;
    }
    false
}

fn set_all_channels(s: SettingsNotificationsScreen&, channel: NotificationChannel, chinese: bool = false) {
    s.open_menu = menu_none();
    if s.values.set_all_channels(channel) {
        let prefix = if chinese { "全部通知已设为" } else { "All types set to" };
        let ch_lbl = if chinese { channel.label_zh() } else { channel.label() };
        s.emit_saved(str(prefix, ": ", ch_lbl));
    }
}

fn toggle_quiet_hours(s: SettingsNotificationsScreen&, chinese: bool = false) {
    s.values.quiet_hours.enabled = !s.values.quiet_hours.enabled;
    s.open_menu = menu_none();
    let msg = if s.values.quiet_hours.enabled {
        if chinese { "夜间免打扰已开启" } else { "Quiet hours enabled" }
    } else {
        if chinese { "夜间免打扰已关闭" } else { "Quiet hours disabled" }
    };
    s.emit_saved(msg);
}

fn set_quiet_window(
    s: SettingsNotificationsScreen&,
    from: const u8[:],
    to: const u8[:],
    chinese: bool = false,
) {
    s.open_menu = menu_none();
    if s.values.quiet_hours.from != from || s.values.quiet_hours.to != to {
        s.values.quiet_hours.from = buf16(from);
        s.values.quiet_hours.to = buf16(to);
        s.emit_saved(if chinese { "免打扰时段已更新" } else { "Quiet hours updated" });
    }
}

// --- Dropdown Menu State Helpers ---

fn initial_menu_highlight(s: const SettingsNotificationsScreen&, which: OpenMenu) -> i64 {
    match which.kind {
        DigestTime => {
            for i in 0..7 {
                if s.values.digest_time == DIGEST_TIMES[i] { return i; }
            }
            1
        },
        NotifyAll => 0,
        TypeChannel => {
            if which.row_idx >= 0 && which.row_idx < s.values.types.len {
                return channel_index(s.values.types[which.row_idx].channel);
            }
            0
        },
        QuietFrom => {
            for i in 0..5 {
                if s.values.quiet_hours.from == QUIET_FROM_TIMES[i] { return i; }
            }
            2
        },
        QuietTo => {
            for i in 0..5 {
                if s.values.quiet_hours.to == QUIET_TO_TIMES[i] { return i; }
            }
            2
        },
        None => 0,
    }
}

fn toggle_menu(s: SettingsNotificationsScreen&, which: OpenMenu) {
    if menu_eq(s.open_menu, which) {
        s.open_menu = menu_none();
    } else {
        s.open_menu = which;
        s.last_menu = which;
        s.menu_highlight = s.initial_menu_highlight(which);
    }
}

fn confirm_menu_choice(s: SettingsNotificationsScreen&, which: OpenMenu, idx: i64, chinese: bool) {
    match which.kind {
        DigestTime => {
            if idx >= 0 && idx < 7 {
                s.set_digest_time(DIGEST_TIMES[idx], chinese);
            }
        },
        NotifyAll => {
            if idx >= 0 && idx < 4 {
                s.set_all_channels(channel_at(idx), chinese);
            }
        },
        TypeChannel => {
            if which.row_idx >= 0 && which.row_idx < s.values.types.len && idx >= 0 && idx < 4 {
                let target_id = s.values.types[which.row_idx].id;
                let _ = s.set_channel(target_id, channel_at(idx), chinese);
            }
        },
        QuietFrom => {
            if idx >= 0 && idx < 5 {
                let to_copy = s.values.quiet_hours.to;
                s.set_quiet_window(QUIET_FROM_TIMES[idx], to_copy, chinese);
            }
        },
        QuietTo => {
            if idx >= 0 && idx < 5 {
                let from_copy = s.values.quiet_hours.from;
                s.set_quiet_window(from_copy, QUIET_TO_TIMES[idx], chinese);
            }
        },
        None => {},
    }
}

// --- Frame Input Processing ---

fn update(s: SettingsNotificationsScreen&, ui: kui_ui::Ui&, base: u64) {
    if s.started_at < 0.0 {
        s.started_at = kui_ui::now_secs();
    }

    if s.loading {
        s.open_menu = menu_none();
        return;
    }

    let shell_overlay_open = !s.standalone && (
        s.shell.cmd_open
        || s.shell.ws_menu_open
        || s.shell.user_menu_open
        || s.shell.mobile_side_open
    );

    // 1. Keyboard navigation when any combobox dropdown is open (Escape, Down/j, Up/k, Return)
    var menu_handled = false;
    if !shell_overlay_open && s.open_menu.kind != OpenMenuKind.None {
        let cnt = menu_len(s.open_menu);
        for i in 0..ui.events.len {
            let ev = ui.events[i];
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                let has_mod = ev.meta || ev.ctrl || ev.alt;
                if k == "Escape" {
                    s.open_menu = menu_none();
                    menu_handled = true;
                } else if cnt > 0 && (k == "Down" || k == "ArrowDown" || (!has_mod && k == "j")) {
                    s.menu_highlight = (s.menu_highlight + 1) % cnt;
                    menu_handled = true;
                } else if cnt > 0 && (k == "Up" || k == "ArrowUp" || (!has_mod && k == "k")) {
                    s.menu_highlight = (s.menu_highlight + cnt - 1) % cnt;
                    menu_handled = true;
                } else if cnt > 0 && (k == "Return" || k == "Enter") {
                    let chosen = s.menu_highlight;
                    s.confirm_menu_choice(s.open_menu, chosen, ui.chinese);
                    menu_handled = true;
                }
            }
        }
    }

    let digest_trg_eid = key(base, "digest-time");
    let all_trg_eid = key(base, "notify-all-btn");
    let qf_trg_eid = key(base, "quiet-from");
    let qt_trg_eid = key(base, "quiet-to");
    let scrim_eid = key(base, "select-scrim");

    // 2. Popover option hover-highlight sync, option clicks, and click-outside dismissal
    if !menu_handled && s.open_menu.kind != OpenMenuKind.None {
        let cnt = menu_len(s.open_menu);
        let moved = ui.has_mouse_move();
        for idx in 0..cnt {
            let oid = opt_eid(base, idx);
            if moved && ui.is_hovered(oid) {
                s.menu_highlight = idx;
            }
            if ui.was_clicked(oid) {
                s.confirm_menu_choice(s.open_menu, idx, ui.chinese);
                menu_handled = true;
                break;
            }
        }
        if !menu_handled && ui.was_clicked(scrim_eid) {
            let pt = ui.mouse_pos;
            var switched = false;
            if s.values.digest_enabled && point_in_bounds(ui.bounds_of(digest_trg_eid), pt) {
                s.toggle_menu(menu_digest());
                switched = true;
            } else if !s.is_empty() && point_in_bounds(ui.bounds_of(all_trg_eid), pt) {
                s.toggle_menu(menu_notify_all());
                switched = true;
            } else if s.values.quiet_hours.enabled && point_in_bounds(ui.bounds_of(qf_trg_eid), pt) {
                s.toggle_menu(menu_quiet_from());
                switched = true;
            } else if s.values.quiet_hours.enabled && point_in_bounds(ui.bounds_of(qt_trg_eid), pt) {
                s.toggle_menu(menu_quiet_to());
                switched = true;
            } else if !s.is_empty() {
                for ri in 0..s.values.types.len {
                    if filter_matches(s.channel_filter, s.values.types[ri].channel)
                        && point_in_bounds(ui.bounds_of(type_trig_eid(base, ri)), pt)
                    {
                        s.toggle_menu(menu_type_channel(ri));
                        switched = true;
                        break;
                    }
                }
            }
            if !switched {
                s.open_menu = menu_none();
            }
            menu_handled = true;
        }
    }

    // 3. Combobox trigger clicks when no menu intercepted this frame
    if !menu_handled {
        if s.values.digest_enabled && ui.was_clicked(digest_trg_eid) {
            s.toggle_menu(menu_digest());
            menu_handled = true;
        } else if !s.is_empty() && ui.was_clicked(all_trg_eid) {
            s.toggle_menu(menu_notify_all());
            menu_handled = true;
        } else if s.values.quiet_hours.enabled && ui.was_clicked(qf_trg_eid) {
            s.toggle_menu(menu_quiet_from());
            menu_handled = true;
        } else if s.values.quiet_hours.enabled && ui.was_clicked(qt_trg_eid) {
            s.toggle_menu(menu_quiet_to());
            menu_handled = true;
        } else if !s.is_empty() {
            for ri in 0..s.values.types.len {
                if ui.was_clicked(type_trig_eid(base, ri)) {
                    s.toggle_menu(menu_type_channel(ri));
                    menu_handled = true;
                    break;
                }
            }
        }
    }

    // 4. Filter tabs, filter reset CTA, and empty restore-defaults CTA
    if !menu_handled {
        for fi in 0..4 {
            if ui.was_clicked(filter_tab_eid(base, fi)) {
                let target_f = FILTER_ALL[fi];
                if s.channel_filter != target_f {
                    s.channel_filter = target_f;
                    s.open_menu = menu_none();
                }
                break;
            }
        }
        if ui.was_clicked(key(base, "notif-filter-reset")) {
            s.channel_filter = ChannelFilter.All;
            s.open_menu = menu_none();
        }
        if ui.was_clicked(key(base, "restore-defaults-btn")) {
            s.reset_defaults(ui.chinese);
        }
    }
}

// --- Extracted UI Builders (Compiler-Safe & Pixel-Exact) ---

fn render_combobox_trigger(
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    lead_icon: kui_ui::El,
    value_text: const u8[:],
    width: f32,
    is_open: bool,
    narrow_full: bool,
    input_surface: kgpui::Hsla,
    input_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hov = ui.is_hovered(eid);
    let border_c = if is_open || hov { p.line_strong } else { input_border };
    let chev = if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown };

    var trig = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.ComboBox)
        .aria_label(aria)
        .expanded(is_open)
        .tab_index(0)
        .relative()
        .h(32.0)
        .pl(10.0)
        .pr(8.0)
        .rounded(7.0)
        .bg(input_surface)
        .border_1()
        .border_color(border_c)
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer();
    if narrow_full {
        trig = trig.w_full();
    } else {
        trig = trig.w(width).flex_none();
    }
    trig.child(lead_icon)
        .child(
            kui_ui::text_el(ui, value_text)
                .flex_1()
                .min_w_0()
                .truncate()
                .text_size(13.0)
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
        .child(kui::pro_icon(ui, chev, 14.0, p.muted))
}

fn render_filter_tab(
    ui: kui_ui::Ui&,
    tab_eid: u64,
    label_txt: const u8[:],
    selected: bool,
    pill_ready: bool,
    narrow: bool,
    seg_pill_bg: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let hov = ui.is_hovered(tab_eid);
    var tab = kui_ui::div(ui)
        .id_u64(tab_eid)
        .role(kgpui::Role.Tab)
        .aria_label(label_txt)
        .selected(selected)
        .tab_index(0)
        .relative()
        .h_full()
        .px_pad(if narrow { 8.0 } else { 10.0 })
        .rounded(6.0)
        .bg(if selected && !pill_ready { seg_pill_bg } else { kgpui::transparent_black() })
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, label_txt)
                .text_size(12.0)
                .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if selected || hov { p.ink } else { p.muted })
                .whitespace_nowrap(),
        );
    if selected && !pill_ready {
        tab = tab.border_1().border_color(p.line);
    }
    tab
}

fn render_type_row(
    ui: kui_ui::Ui&,
    row_eid: u64,
    trig_eid: u64,
    title_txt: const u8[:],
    note_txt: const u8[:],
    ch: NotificationChannel,
    is_open: bool,
    narrow: bool,
    input_surface: kgpui::Hsla,
    input_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let aria_txt = str(kui::tr(ui, "Where to send", "投递方式："), " ", title_txt);
    let select_el = render_combobox_trigger(
        ui,
        trig_eid,
        aria_txt,
        ch.render_channel_icon(ui, 16.0, p.muted),
        ch.label_tr(ui),
        176.0,
        is_open,
        narrow,
        input_surface,
        input_border,
        p,
    );

    var row = kui_ui::div(ui)
        .id_u64(row_eid)
        .min_h(56.0)
        .py_pad(if narrow { 12.0 } else { 10.0 })
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .border_t_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w_0()
                .flex_col()
                .child(
                    kui_ui::text_el(ui, title_txt)
                        .text_size(13.0)
                        .line_height(20.0)
                        .font_medium()
                        .text_color(p.strong),
                )
                .child(
                    kui_ui::text_el(ui, note_txt)
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted),
                ),
        )
        .child(select_el);

    if narrow {
        row = row.flex_col().items_stretch().gap(10.0);
    } else {
        row = row.flex_row().items_center().justify_between().gap(24.0);
    }
    row
}

fn render_menu_option(
    ui: kui_ui::Ui&,
    oid: u64,
    interactive: bool,
    rich: bool,
    row_h: f32,
    lead_icon: kui_ui::El,
    opt_label: const u8[:],
    opt_desc: const u8[:],
    selected: bool,
    highlighted: bool,
    p: kui::ProPalette,
) -> kui_ui::El {
    var text_col = kui_ui::div(ui)
        .flex_1()
        .min_w_0()
        .flex_col()
        .gap(1.0)
        .child(
            kui_ui::text_el(ui, opt_label)
                .truncate()
                .text_size(13.0)
                .font_weight(if selected { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if selected { p.ink } else { p.text })
                .whitespace_nowrap(),
        );
    if rich && opt_desc.len > 0 {
        text_col = text_col.child(
            kui_ui::text_el(ui, opt_desc)
                .truncate()
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.faint)
                .whitespace_nowrap(),
        );
    }

    var row = kui_ui::div(ui)
        .min_h(row_h)
        .px_pad(10.0)
        .py_pad(if rich { 6.0 } else { 5.0 })
        .rounded(7.0)
        .bg(if highlighted { p.hover } else { kgpui::transparent_black() })
        .flex_row()
        .items_center()
        .justify_between()
        .gap(9.0);
    if interactive {
        row = row
            .id_u64(oid)
            .role(if rich { kgpui::Role.MenuItem } else { kgpui::Role.ListBoxOption })
            .aria_label(opt_label)
            .hover_bg(p.hover)
            .cursor_pointer();
        if !rich {
            row = row.selected(selected);
        }
    }
    row = row.child(
        kui_ui::div(ui)
            .flex_1()
            .min_w_0()
            .flex_row()
            .items_center()
            .gap(9.0)
            .child(lead_icon)
            .child(text_col),
    );
    if selected {
        row = row.child(kui_ui::svg_el(ui, CHECK_SVG, 14.0, 24.0, p.ink));
    }
    row
}

fn render_open_dropdown(
    s: const SettingsNotificationsScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    which: OpenMenu,
    is_open: bool,
    pop_amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let trg_eid = match which.kind {
        DigestTime => key(base, "digest-time"),
        NotifyAll => key(base, "notify-all-btn"),
        TypeChannel => type_trig_eid(base, which.row_idx),
        QuietFrom => key(base, "quiet-from"),
        QuietTo => key(base, "quiet-to"),
        None => key(base, "digest-time"),
    };
    let anchor = ui.bounds_of(trg_eid);
    if anchor.size.width < 1.0 && is_open {
        ui.request_animation_frame();
    }

    let min_w: f32 = match which.kind {
        DigestTime => 136.0,
        QuietFrom => 136.0,
        QuietTo => 136.0,
        NotifyAll => 214.0,
        TypeChannel => 190.0,
        None => 136.0,
    };
    let menu_w = max(min_w, anchor.size.width);
    let rich = which.kind == OpenMenuKind.NotifyAll;
    let row_h: f32 = if rich { 44.0 } else { 32.0 };
    let header_h: f32 = if rich { 26.0 } else { 0.0 };
    let cnt = menu_len(which);
    let est_h: f32 = min(300.0, cnt * row_h + header_h + 8.0);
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

    var list = kui_ui::div(ui)
        .max_h(288.0)
        .overflow_y_scroll()
        .flex_col()
        .gap(1.0);
    if is_open {
        list = list
            .id_u64(key(base, "select-listbox"))
            .role(if rich { kgpui::Role.Menu } else { kgpui::Role.ListBox });
    }

    if rich {
        list = list.child(
            kui_ui::text_el(ui, kui::tr(ui, "Set every type to", "将全部通知设为"))
                .px_pad(10.0)
                .pt(6.0)
                .pb(4.0)
                .text_size(12.0)
                .line_height(16.0)
                .font_medium()
                .text_color(p.faint),
        );
    }

    match which.kind {
        DigestTime => {
            for idx in 0..7 {
                let t = DIGEST_TIMES[idx];
                let sel = s.values.digest_time == t;
                list = list.child(render_menu_option(
                    ui,
                    opt_eid(base, idx),
                    is_open,
                    false,
                    row_h,
                    render_time_glyph(t, ui, 15.0, p.muted),
                    t,
                    "",
                    sel,
                    s.menu_highlight == idx,
                    p,
                ));
            }
        },
        QuietFrom => {
            for idx in 0..5 {
                let t = QUIET_FROM_TIMES[idx];
                let sel = s.values.quiet_hours.from == t;
                list = list.child(render_menu_option(
                    ui,
                    opt_eid(base, idx),
                    is_open,
                    false,
                    row_h,
                    render_time_glyph(t, ui, 15.0, p.muted),
                    t,
                    "",
                    sel,
                    s.menu_highlight == idx,
                    p,
                ));
            }
        },
        QuietTo => {
            for idx in 0..5 {
                let t = QUIET_TO_TIMES[idx];
                let sel = s.values.quiet_hours.to == t;
                list = list.child(render_menu_option(
                    ui,
                    opt_eid(base, idx),
                    is_open,
                    false,
                    row_h,
                    render_time_glyph(t, ui, 15.0, p.muted),
                    t,
                    "",
                    sel,
                    s.menu_highlight == idx,
                    p,
                ));
            }
        },
        NotifyAll => {
            for idx in 0..4 {
                let ch = ALL[idx];
                var all_match = s.values.types.len > 0;
                for ri in 0..s.values.types.len {
                    if s.values.types[ri].channel != ch {
                        all_match = false;
                        break;
                    }
                }
                list = list.child(render_menu_option(
                    ui,
                    opt_eid(base, idx),
                    is_open,
                    true,
                    row_h,
                    ch.render_channel_icon(ui, 15.0, p.muted),
                    ch.label_tr(ui),
                    ch.desc_tr(ui),
                    all_match,
                    s.menu_highlight == idx,
                    p,
                ));
            }
        },
        TypeChannel => {
            let cur_ch = if which.row_idx >= 0 && which.row_idx < s.values.types.len {
                s.values.types[which.row_idx].channel
            } else {
                NotificationChannel.Both
            };
            for idx in 0..4 {
                let ch = ALL[idx];
                list = list.child(render_menu_option(
                    ui,
                    opt_eid(base, idx),
                    is_open,
                    false,
                    row_h,
                    ch.render_channel_icon(ui, 15.0, p.muted),
                    ch.label_tr(ui),
                    "",
                    cur_ch == ch,
                    s.menu_highlight == idx,
                    p,
                ));
            }
        },
        None => {},
    }

    var panel = kui_ui::div(ui)
        .w(menu_w)
        .p(4.0)
        .rounded(12.0)
        .bg(menu_bg)
        .border_1()
        .border_color(p.line_strong)
        .shadow_lg()
        .child(kui::pro_view_transition(
            ui,
            key(base, "select-menu-vtx"),
            menu_key_id(which),
            list,
        ));
    if is_open {
        panel = panel.id_u64(key(base, "select-popover"));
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

// --- Loading Skeleton (Exact 1:1 Port of settings_notifications.rs:1262-1509) ---

fn render_skel_type_row(
    ui: kui_ui::Ui&,
    idx: i64,
    ch_w: f32,
    max_sub_w: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let p_off = phase + 0.4 + idx * 0.05;
    let w1 = min(max_sub_w, 84.0 + (idx % 3) * 24.0);
    let w2 = min(max_sub_w, 176.0 + (idx % 4) * 22.0);
    kui_ui::div(ui)
        .min_h(56.0)
        .py_pad(10.0)
        .pl(16.0)
        .pr(12.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, w1, 12.0, 4.0, p_off))
                .child(kui::pro_skeleton_bar_shimmer(ui, w2, 10.0, 4.0, p_off + 0.02)),
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, ch_w, 32.0, 7.0, p_off + 0.04))
}

fn render_loading_skeleton(
    ui: kui_ui::Ui&,
    base: u64,
    narrow: bool,
    page_w: f32,
    phase: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let ch_w: f32 = if narrow { 130.0 } else { 176.0 };
    let max_switch_sub = if narrow { max(110.0, page_w - 110.0) } else { 260.0 };
    let max_type_sub = if narrow { max(100.0, page_w - ch_w - 92.0) } else { 260.0 };

    var types_skel = kui_ui::div(ui)
        .mt(12.0)
        .w_full()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .h(40.0)
                .pl(16.0)
                .pr(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(kui::pro_skeleton_bar_shimmer(ui, 92.0, 11.0, 4.0, phase + 0.36))
                .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 14.0, 4.0, phase + 0.38)),
        );
    for idx in 0..8 {
        types_skel = types_skel.child(render_skel_type_row(ui, idx, ch_w, max_type_sub, phase, p));
    }

    kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .max_w(760.0)
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Notifications", "通知"))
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
                    "Choose what you hear about and where. Everything still lands in your inbox.",
                    "选择你想接收的通知内容与投递方式。所有消息仍会保留在收件箱中。",
                ),
            )
            .mt(4.0)
            .text_size(13.0)
            .line_height(20.0)
            .text_color(p.text),
        )
        // Digest skeleton
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Digest", "邮件摘要"))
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
                            "One email instead of many – what happened while you were away.",
                            "将多封通知合并为一封邮件——汇总你离开期间的动态。",
                        ),
                    )
                    .mt(2.0)
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(p.muted),
                ),
        )
        .child(
            kui_ui::div(ui)
                .mt(12.0)
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .min_h(60.0)
                        .py_pad(10.0)
                        .pl(16.0)
                        .pr(12.0)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(16.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(6.0)
                                .child(kui::pro_skeleton_bar_shimmer(ui, 92.0, 12.0, 4.0, phase))
                                .child(kui::pro_skeleton_bar_shimmer(ui, min(228.0, max_switch_sub), 10.0, 4.0, phase + 0.05)),
                        )
                        .child(kui::pro_skeleton_bar_shimmer(ui, 34.0, 20.0, 10.0, phase + 0.10)),
                )
                .child(
                    kui_ui::div(ui)
                        .min_h(60.0)
                        .py_pad(10.0)
                        .pl(16.0)
                        .pr(12.0)
                        .border_t_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(16.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(6.0)
                                .child(kui::pro_skeleton_bar_shimmer(ui, 68.0, 12.0, 4.0, phase + 0.14))
                                .child(kui::pro_skeleton_bar_shimmer(ui, min(156.0, max_type_sub), 10.0, 4.0, phase + 0.18)),
                        )
                        .child(kui::pro_skeleton_bar_shimmer(ui, 112.0, 32.0, 7.0, phase + 0.22)),
                )
                .child(
                    kui_ui::div(ui)
                        .min_h(60.0)
                        .py_pad(10.0)
                        .pl(16.0)
                        .pr(12.0)
                        .border_t_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(16.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_col()
                                .gap(6.0)
                                .child(kui::pro_skeleton_bar_shimmer(ui, 134.0, 12.0, 4.0, phase + 0.26))
                                .child(kui::pro_skeleton_bar_shimmer(ui, min(248.0, max_switch_sub), 10.0, 4.0, phase + 0.30)),
                        )
                        .child(kui::pro_skeleton_bar_shimmer(ui, 34.0, 20.0, 10.0, phase + 0.34)),
                ),
        )
        // Notification types skeleton
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Notification types", "通知类型"))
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
                            "Choose where each one is delivered.",
                            "为每种事件选择投递渠道。",
                        ),
                    )
                    .mt(2.0)
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(p.muted),
                ),
        )
        .child(types_skel)
        // Quiet hours skeleton
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Quiet hours", "免打扰时段"))
                .mt(36.0)
                .text_size(14.0)
                .line_height(20.0)
                .font_medium()
                .text_color(p.strong),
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
                .pl(16.0)
                .pr(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(16.0)
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 124.0, 12.0, 4.0, phase + 0.80))
                        .child(kui::pro_skeleton_bar_shimmer(ui, min(236.0, max_switch_sub), 10.0, 4.0, phase + 0.84)),
                )
                .child(kui::pro_skeleton_bar_shimmer(ui, 34.0, 20.0, 10.0, phase + 0.88)),
        )
}

// --- Page Body Render (Exact 1:1 Port of settings_notifications.rs:1511-2364) ---

fn render_page(s: SettingsNotificationsScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32) -> kui_ui::El {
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
    let top_pad: f32 = if narrow && s.standalone { 32.0 } else { 46.0 };

    let input_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let input_border = if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.14)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.09)
    };

    let body = if s.loading {
        render_loading_skeleton(ui, base, narrow, page_w, phase, p)
    } else {
        // ── 1. Digest section ────────────────────────────────────────────────────
        let digest_sw, next_digest = kui::pro_switch_aria(
            ui,
            str(s.id_str, "-digest-sw"),
            s.values.digest_enabled,
            kui::tr(ui, "Daily digest", "每日摘要"),
            34.0,
            20.0,
            false,
        );
        if next_digest != s.values.digest_enabled {
            s.toggle_digest(ui.chinese);
        }

        let weekly_sw, next_weekly = kui::pro_switch_aria(
            ui,
            str(s.id_str, "-weekly-report-sw"),
            s.values.weekly_report,
            kui::tr(ui, "Weekly usage report", "每周用量报告"),
            34.0,
            20.0,
            false,
        );
        if next_weekly != s.values.weekly_report {
            s.toggle_weekly_report(ui.chinese);
        }

        var digest_card = kui_ui::div(ui)
            .id_u64(key(base, "digest-card"))
            .mt(12.0)
            .w_full()
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "row-digest"))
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
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Daily digest", "每日摘要"))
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
                                        "Approvals waiting, runs that finished or failed, and mentions",
                                        "汇总待审批请求、已完成或失败的运行任务及提及",
                                    ),
                                )
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted),
                            ),
                    )
                    .child(digest_sw),
            );

        let digest_fold_amt = kui::pro_phase(
            ui,
            key(base, "digest-time-fold-phase"),
            s.values.digest_enabled,
            0.24,
            0.18,
        );
        if digest_fold_amt > 0.001 {
            let dt_open = menu_eq(s.open_menu, menu_digest());
            let dt_trigger = render_combobox_trigger(
                ui,
                key(base, "digest-time"),
                kui::tr(ui, "Digest time", "摘要发送时间"),
                render_time_glyph(s.values.digest_time, ui, 16.0, p.muted),
                s.values.digest_time,
                112.0,
                dt_open,
                narrow,
                input_surface,
                input_border,
                p,
            );
            let tz_sub = str(kui::tr(ui, "In your time zone", "按你的时区发送"), ", ", s.values.timezone);
            var digest_send_row = kui_ui::div(ui)
                .min_h(60.0)
                .py_pad(if narrow { 12.0 } else { 10.0 })
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .border_t_1()
                .border_color(p.line)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Send at", "发送时间"))
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(
                            kui_ui::text_el(ui, tz_sub)
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted),
                        ),
                )
                .child(dt_trigger);
            if narrow {
                digest_send_row = digest_send_row.flex_col().items_stretch().gap(10.0);
            } else {
                digest_send_row = digest_send_row.flex_row().items_center().justify_between().gap(24.0);
            }
            digest_card = digest_card.child(kui::pro_fold(
                ui,
                key(base, "digest-time-fold"),
                digest_fold_amt,
                if narrow { 96.0 } else { 60.0 },
                digest_send_row,
            ));
        }

        digest_card = digest_card.child(
            kui_ui::div(ui)
                .id_u64(key(base, "row-weekly"))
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
                            kui_ui::text_el(ui, kui::tr(ui, "Weekly usage report", "每周用量报告"))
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
                                    "Credits spent, the busiest agents and the models used, every Monday",
                                    "每周一发送积分消耗、最活跃智能体及所用模型统计",
                                ),
                            )
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted),
                        ),
                )
                .child(weekly_sw),
        );

        // ── 2. Notification types section ────────────────────────────────────────
        let is_types_empty = s.is_empty();
        let types_inner = if is_types_empty {
            let empty_bg = if p.dark {
                kgpui::hsla(0.0, 0.0, 1.0, 0.03)
            } else {
                kgpui::hsla(0.0, 0.0, 0.0, 0.02)
            };
            let restore_eid = key(base, "restore-defaults-btn");
            let restore_lbl = kui::tr(ui, "Restore defaults", "恢复默认");
            let restore_btn = kui_ui::div(ui)
                .id_u64(restore_eid)
                .role(kgpui::Role.Button)
                .aria_label(restore_lbl)
                .tab_index(0)
                .h(28.0)
                .px_pad(10.0)
                .rounded(7.0)
                .bg(p.card)
                .hover_bg(p.chip_hover)
                .border_1()
                .border_color(p.line_strong)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, restore_lbl)
                        .text_size(12.5)
                        .font_medium()
                        .text_color(p.ink)
                        .whitespace_nowrap(),
                );

            kui_ui::div(ui)
                .id_u64(key(base, "types-empty-card"))
                .mt(12.0)
                .w_full()
                .rounded(12.0)
                .bg(empty_bg)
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
                        .rounded(10.0)
                        .bg(p.chip)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Bell, 18.0, p.muted)),
                )
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No notification types", "暂无通知类型"))
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink),
                )
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Restore the default event list to choose where each notification is delivered.",
                            "恢复默认事件列表以配置每项通知的投递渠道。",
                        ),
                    )
                    .max_w(320.0)
                    .text_size(13.0)
                    .line_height(19.0)
                    .text_color(p.muted)
                    .text_center(),
                )
                .child(kui_ui::div(ui).pt(4.0).child(restore_btn))
        } else {
            let active_f = s.channel_filter;
            let active_fi = filter_index(active_f);
            let seg_track_bg = if p.dark {
                kgpui::hsla(0.0, 0.0, 1.0, 0.04)
            } else {
                kgpui::hsla(0.0, 0.0, 0.0, 0.035)
            };
            let seg_pill_bg = if p.dark {
                kgpui::hsla(0.0, 0.0, 1.0, 0.11)
            } else {
                kui_ui::rgb(0xffffff)
            };

            let filter_bar_eid = key(base, "notif-ch-filter-bar");
            let active_tab_eid = filter_tab_eid(base, active_fi);
            let pill_ready = ui.bounds_of(filter_bar_eid).size.width >= 1.0
                && ui.bounds_of(active_tab_eid).size.height >= 1.0;

            var filter_bar = kui_ui::div(ui)
                .id_u64(filter_bar_eid)
                .role(kgpui::Role.TabList)
                .aria_label(kui::tr(ui, "Filter by delivery channel", "按投递渠道筛选"))
                .relative()
                .h(32.0)
                .p(3.0)
                .rounded(8.0)
                .bg(seg_track_bg)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(kui::pro_pill_indicator(
                    ui,
                    filter_bar_eid,
                    active_tab_eid,
                    6.0,
                    seg_pill_bg,
                    p.line,
                    !p.dark,
                ));

            for fi in 0..4 {
                let filt = FILTER_ALL[fi];
                var cnt: i64 = 0;
                for ri in 0..s.values.types.len {
                    if filter_matches(filt, s.values.types[ri].channel) {
                        cnt += 1;
                    }
                }
                let lbl = str(filter_label_tr(filt, ui), " (", cnt, ")");
                filter_bar = filter_bar.child(render_filter_tab(
                    ui,
                    filter_tab_eid(base, fi),
                    lbl,
                    active_fi == fi,
                    pill_ready,
                    narrow,
                    seg_pill_bg,
                    p,
                ));
            }

            let all_open = menu_eq(s.open_menu, menu_notify_all());
            let all_eid = key(base, "notify-all-btn");
            let all_hov = ui.is_hovered(all_eid);
            var all_btn = kui_ui::div(ui)
                .id_u64(all_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Notify on – for every type", "统一设置全部通知渠道"))
                .expanded(all_open)
                .tab_index(0)
                .relative()
                .h(28.0)
                .px_pad(6.0)
                .rounded(6.0)
                .bg(if all_open { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .gap(4.0)
                .cursor_pointer()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Notify on", "通知渠道"))
                        .text_size(12.0)
                        .text_color(if all_open || all_hov { p.ink } else { p.muted })
                        .whitespace_nowrap(),
                )
                .child(kui::pro_icon(
                    ui,
                    if all_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
                    13.0,
                    if all_open || all_hov { p.ink } else { p.muted },
                ));
            if !narrow {
                all_btn = all_btn.w(176.0).flex_none();
            }

            var thead = kui_ui::div(ui)
                .id_u64(key(base, "types-thead"))
                .h(40.0)
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .flex_row()
                .items_center();
            if narrow {
                thead = thead.justify_end();
            } else {
                thead = thead
                    .justify_between()
                    .gap(24.0)
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Notify me about", "通知事件"))
                            .text_size(12.0)
                            .text_color(p.muted),
                    );
            }
            thead = thead.child(all_btn);

            var rows_box = kui_ui::div(ui).w_full().flex_col();
            var matched_count: i64 = 0;
            for ri in 0..s.values.types.len {
                if !filter_matches(active_f, s.values.types[ri].channel) {
                    continue;
                }
                matched_count += 1;
                let row_open = menu_eq(s.open_menu, menu_type_channel(ri));
                rows_box = rows_box.child(render_type_row(
                    ui,
                    type_row_eid(base, ri),
                    type_trig_eid(base, ri),
                    localized_type_title(s.values.types[ri], ui),
                    localized_type_note(s.values.types[ri], ui),
                    s.values.types[ri].channel,
                    row_open,
                    narrow,
                    input_surface,
                    input_border,
                    p,
                ));
            }

            if matched_count == 0 {
                let reset_lbl = kui::tr(ui, "Show all", "显示全部");
                rows_box = rows_box.child(
                    kui_ui::div(ui)
                        .py_pad(28.0)
                        .px_pad(16.0)
                        .border_t_1()
                        .border_color(p.line)
                        .flex_col()
                        .items_center()
                        .gap(6.0)
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(
                                    ui,
                                    "No notification types use this channel.",
                                    "当前没有使用此渠道的通知类型。",
                                ),
                            )
                            .text_size(13.0)
                            .text_color(p.muted),
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(key(base, "notif-filter-reset"))
                                .role(kgpui::Role.Button)
                                .aria_label(reset_lbl)
                                .tab_index(0)
                                .px_pad(10.0)
                                .h(26.0)
                                .rounded(6.0)
                                .bg(p.chip)
                                .hover_bg(p.hover)
                                .focus_ring(p.focus)
                                .flex_row()
                                .items_center()
                                .cursor_pointer()
                                .child(
                                    kui_ui::text_el(ui, reset_lbl)
                                        .text_size(12.0)
                                        .font_medium()
                                        .text_color(p.ink)
                                        .whitespace_nowrap(),
                                ),
                        ),
                );
            }

            let ch_vtx_key = active_fi * 2 + (if matched_count == 0 { 1 } else { 0 });
            let types_card = kui_ui::div(ui)
                .id_u64(key(base, "types-card"))
                .mt(10.0)
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .child(thead)
                .child(kui::pro_view_transition(
                    ui,
                    key(base, "notif-channel-vtx"),
                    ch_vtx_key,
                    rows_box,
                ));

            kui_ui::div(ui)
                .mt(12.0)
                .w_full()
                .flex_col()
                .child(kui_ui::div(ui).flex_row().items_center().child(filter_bar))
                .child(types_card)
        };

        let types_content = kui::pro_view_transition(
            ui,
            key(base, "notif-types-vtx"),
            if is_types_empty { 1 } else { 2 },
            types_inner,
        );

        // ── 3. Quiet hours section ───────────────────────────────────────────────
        let quiet_sw, next_quiet = kui::pro_switch_aria(
            ui,
            str(s.id_str, "-quiet-hours-sw"),
            s.values.quiet_hours.enabled,
            kui::tr(ui, "Hold pushes at night", "夜间暂缓推送"),
            34.0,
            20.0,
            false,
        );
        if next_quiet != s.values.quiet_hours.enabled {
            s.toggle_quiet_hours(ui.chinese);
        }

        var quiet_card = kui_ui::div(ui)
            .id_u64(key(base, "quiet-card"))
            .mt(12.0)
            .w_full()
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "row-quiet"))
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
                            .flex_1()
                            .min_w_0()
                            .flex_col()
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Hold pushes at night", "夜间暂缓推送"))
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
                                        "Mobile pushes wait until morning; emails are sent as usual",
                                        "移动端推送将延后至清晨发送，邮件照常投递",
                                    ),
                                )
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted),
                            ),
                    )
                    .child(quiet_sw),
            );

        let quiet_fold_amt = kui::pro_phase(
            ui,
            key(base, "quiet-schedule-fold-phase"),
            s.values.quiet_hours.enabled,
            0.24,
            0.18,
        );
        if quiet_fold_amt > 0.001 {
            let qf_open = menu_eq(s.open_menu, menu_quiet_from());
            let qt_open = menu_eq(s.open_menu, menu_quiet_to());
            let from_trig = render_combobox_trigger(
                ui,
                key(base, "quiet-from"),
                kui::tr(ui, "Quiet hours start", "免打扰开始时间"),
                render_time_glyph(s.values.quiet_hours.from, ui, 16.0, p.muted),
                s.values.quiet_hours.from,
                112.0,
                qf_open,
                narrow,
                input_surface,
                input_border,
                p,
            );
            let to_trig = render_combobox_trigger(
                ui,
                key(base, "quiet-to"),
                kui::tr(ui, "Quiet hours end", "免打扰结束时间"),
                render_time_glyph(s.values.quiet_hours.to, ui, 16.0, p.muted),
                s.values.quiet_hours.to,
                112.0,
                qt_open,
                narrow,
                input_surface,
                input_border,
                p,
            );
            let quiet_tz_sub = str(kui::tr(ui, "In your time zone", "按你的时区执行"), ", ", s.values.timezone);

            var from_wrap = kui_ui::div(ui).child(from_trig);
            var to_wrap = kui_ui::div(ui).child(to_trig);
            if narrow {
                from_wrap = from_wrap.flex_1().min_w_0();
                to_wrap = to_wrap.flex_1().min_w_0();
            }

            var pair_row = kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(from_wrap)
                .child(kui_ui::text_el(ui, "–").text_size(13.0).text_color(p.faint))
                .child(to_wrap);
            if narrow {
                pair_row = pair_row.w_full();
            } else {
                pair_row = pair_row.flex_none();
            }

            var quiet_sched_row = kui_ui::div(ui)
                .min_h(60.0)
                .py_pad(if narrow { 12.0 } else { 10.0 })
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .border_t_1()
                .border_color(p.line)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Schedule", "免打扰窗口"))
                                .text_size(13.0)
                                .line_height(20.0)
                                .font_medium()
                                .text_color(p.strong),
                        )
                        .child(
                            kui_ui::text_el(ui, quiet_tz_sub)
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(p.muted),
                        ),
                )
                .child(pair_row);
            if narrow {
                quiet_sched_row = quiet_sched_row.flex_col().items_stretch().gap(10.0);
            } else {
                quiet_sched_row = quiet_sched_row.flex_row().items_center().justify_between().gap(24.0);
            }
            quiet_card = quiet_card.child(kui::pro_fold(
                ui,
                key(base, "quiet-schedule-fold"),
                quiet_fold_amt,
                if narrow { 96.0 } else { 60.0 },
                quiet_sched_row,
            ));
        }

        kui_ui::div(ui)
            .w_full()
            .max_w(760.0)
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Notifications", "通知"))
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
                        "Choose what you hear about and where. Everything still lands in your inbox.",
                        "选择你想接收的通知内容与投递方式。所有消息仍会保留在收件箱中。",
                    ),
                )
                .mt(4.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.text),
            )
            // Section 1: Digest
            .child(
                kui_ui::div(ui)
                    .mt(36.0)
                    .w_full()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Digest", "邮件摘要"))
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
                                "One email instead of many – what happened while you were away.",
                                "将多封通知合并为一封邮件——汇总你离开期间的动态。",
                            ),
                        )
                        .mt(2.0)
                        .max_w(620.0)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.muted),
                    )
                    .child(digest_card),
            )
            // Section 2: Notification types
            .child(
                kui_ui::div(ui)
                    .mt(36.0)
                    .w_full()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Notification types", "通知类型"))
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
                                "Choose where each one is delivered.",
                                "为每种事件选择投递渠道。",
                            ),
                        )
                        .mt(2.0)
                        .max_w(620.0)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.muted),
                    )
                    .child(types_content),
            )
            // Section 3: Quiet hours
            .child(
                kui_ui::div(ui)
                    .mt(36.0)
                    .w_full()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Quiet hours", "免打扰时段"))
                            .text_size(14.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(quiet_card),
            )
    };

    var outer = kui_ui::div(ui)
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
                .pt(top_pad)
                .pb(56.0)
                .px_pad(pad_x)
                .flex_col()
                .items_center()
                .child(
                    kui::pro_view_transition(
                        ui,
                        key(base, "notif-body-vtx"),
                        if s.loading { 1 } else { 2 },
                        body,
                    )
                    .items_center(),
                ),
        );

    // Anchored floating combobox popover (scrim before popover so popover sits above scrim)
    let menu_open = !s.loading && s.open_menu.kind != OpenMenuKind.None;
    let pop_amt = kui::pro_phase(ui, key(base, "select-popover-pres"), menu_open, 0.18, 0.14);
    let shown_menu = if menu_open { s.open_menu } else { s.last_menu };
    let shown_valid = shown_menu.kind != OpenMenuKind.None
        && (shown_menu.kind != OpenMenuKind.TypeChannel
            || (shown_menu.row_idx >= 0 && shown_menu.row_idx < s.values.types.len));
    if !s.loading && shown_valid && (menu_open || pop_amt > 0.005) {
        if menu_open {
            outer = outer.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "select-scrim"))
                    .absolute()
                    .overlay()
                    .z_index(20)
                    .inset_0(),
            );
        }
        outer = outer.child(render_open_dropdown(s, ui, base, shown_menu, menu_open, pop_amt, p));
    }

    // Auto-dismissing bottom-right toast banner (2.60s + hover pause)
    if s.toast_msg.len > 0 {
        outer = outer.child(
            kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, s.toast_msg)
                .overlay()
                .z_index(28),
        );
    }

    outer
}

// --- Top-Level Screen Render (Full AppShell Settings Preset + Standalone Mode) ---

fn render(s: SettingsNotificationsScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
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
        s.emit(SettingsNotificationsEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    } else if s.shell.last_event == kui::AppShellEvent.Back {
        s.emit(SettingsNotificationsEvent.Navigate { label: buf64("Back to app") });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: SettingsNotificationsScreen[16] = [SettingsNotificationsScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("settings-notifications:preview") {
        init_screen(s, "settings-notifications");
    }
    s.render(ui)
}
