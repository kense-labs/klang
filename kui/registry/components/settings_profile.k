// SettingsProfile — Personal profile settings screen with avatar upload/removal,
// identity fields, gated email editing, anchored role/timezone/week-start comboboxes,
// 500-character personal context editor, and inline password setup inside AppShell.
// Faithful 1:1 pure-K source-to-source port of KUI registry/src/components/settings_profile.rs.

namespace kui_settings_profile;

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
import primitives.editor;
import primitives.flyout;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const MAX_PERSONAL_CONTEXT_CHARS: i64 = 500;

const INFO_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12 16V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.125 8.25H12M12.25 8.25C12.25 8.11193 12.1381 8 12 8C11.8619 8 11.75 8.11193 11.75 8.25C11.75 8.38807 11.8619 8.5 12 8.5C12.1381 8.5 12.25 8.38807 12.25 8.25Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
const CHECK_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.1\"/>";

// --- Public Data Types & Events (1:1 Rust Parity) ---

// First day of the calendar week used for reminders, schedules, and reports.
enum WeekStart {
    Monday,
    Sunday,
    Saturday,
}

// Editable personal profile values managed by SettingsProfileScreen.
struct ProfileValues {
    first_name: u8[..128] = [],
    last_name: u8[..128] = [],
    email: u8[..128] = [],
    has_role: bool = false,
    role: u8[..64] = [],
    timezone: u8[..64] = [],
    week_start: WeekStart = WeekStart.Monday,
    context: u8[..2048] = [],
    has_avatar: bool = false,
    avatar: u8[..64] = [],
    has_password: bool = false,
}

// Events emitted by SettingsProfileScreen.
enum SettingsProfileEvent {
    Save { profile: ProfileValues },
    PasswordUpdated,
    LearnMore,
    Navigate { label: u8[..64] },
}

enum OpenMenu {
    None,
    Role,
    Timezone,
    WeekStart,
}

struct SettingsProfileScreen {
    id_str: const u8[:] = "settings-profile",
    shell: kui::AppShell = kui::AppShell {
        id_str: "settings-profile-shell",
        preset: kui::AppShellPreset.Settings,
        active_nav: 0,
        side_cards: false,
        has_work_area: false,
        panel_open: false,
        back_label: "Settings",
        ..
    },
    standalone: bool = false,
    loading: bool = false,
    workspace: u8[..64] = [],
    saved: ProfileValues = ProfileValues {},
    draft: ProfileValues = ProfileValues {},
    avatar_cycle: i64 = 0,
    open_menu: OpenMenu = OpenMenu.None,
    last_menu: OpenMenu = OpenMenu.None,
    menu_highlight: i64 = 0,
    email_editing: bool = false,
    password_open: bool = false,
    password_draft: u8[..256] = [],
    password_revealed: bool = false,
    toast_msg: u8[..128] = [],
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    boot_at: f64 = -1.0,
    page_width: f32 = 720.0,
    last_viewport_w: f32 = 0.0,
    first_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    last_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    email_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, read_only: true, disabled: true, .. },
    context_ed: kui::LongEditor = kui::LongEditor { id: 0, mode: kui::InputMode.Multi, .. },
    password_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Password, masked: true, disabled: true, .. },
    events: SettingsProfileEvent[..16] = [],
}

// --- Static Catalog Tables ---

fn role_count() -> i64 { 8 }

fn role_en(idx: i64) -> const u8[:] {
    if idx == 0 { return "Product & design"; }
    if idx == 1 { return "Engineering"; }
    if idx == 2 { return "Research & data"; }
    if idx == 3 { return "Marketing & sales"; }
    if idx == 4 { return "Operations"; }
    if idx == 5 { return "Finance & legal"; }
    if idx == 6 { return "Founder & leadership"; }
    "Other"
}

fn role_zh(idx: i64) -> const u8[:] {
    if idx == 0 { return "产品与设计"; }
    if idx == 1 { return "研发工程"; }
    if idx == 2 { return "研究与数据"; }
    if idx == 3 { return "市场与商务"; }
    if idx == 4 { return "运营支持"; }
    if idx == 5 { return "财务与法务"; }
    if idx == 6 { return "创始人与管理"; }
    "其他"
}

fn role_option_tr(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    kui::tr(ui, role_en(idx), role_zh(idx))
}

fn role_display_tr(ui: const kui_ui::Ui&, raw: const u8[:]) -> const u8[:] {
    for i in 0..8 {
        if raw == role_en(i) {
            return kui::tr(ui, role_en(i), role_zh(i));
        }
    }
    raw
}

fn role_index_of(raw: const u8[:]) -> i64 {
    for i in 0..8 {
        if raw == role_en(i) { return i; }
    }
    -1
}

fn timezone_count() -> i64 { 8 }

fn timezone_option(idx: i64) -> const u8[:] {
    if idx == 0 { return "Europe/Vienna"; }
    if idx == 1 { return "Europe/London"; }
    if idx == 2 { return "Europe/Berlin"; }
    if idx == 3 { return "America/New_York"; }
    if idx == 4 { return "America/Los_Angeles"; }
    if idx == 5 { return "Asia/Tokyo"; }
    if idx == 6 { return "Asia/Singapore"; }
    "UTC"
}

fn timezone_index_of(raw: const u8[:]) -> i64 {
    for i in 0..8 {
        if raw == timezone_option(i) { return i; }
    }
    -1
}

fn avatar_preset_name(idx: i64) -> const u8[:] {
    let m = idx % 4;
    if m == 0 { return "ocean"; }
    if m == 1 { return "emerald"; }
    if m == 2 { return "amber"; }
    "violet"
}

// --- WeekStart Helpers ---

fn week_start_all() -> WeekStart[3] {
    [WeekStart.Monday, WeekStart.Sunday, WeekStart.Saturday]
}

fn label(day: WeekStart) -> const u8[:] {
    match day {
        Monday => "Monday",
        Sunday => "Sunday",
        Saturday => "Saturday",
    }
}

fn label_tr(day: WeekStart, ui: const kui_ui::Ui&) -> const u8[:] {
    match day {
        Monday => kui::tr(ui, "Monday", "星期一"),
        Sunday => kui::tr(ui, "Sunday", "星期日"),
        Saturday => kui::tr(ui, "Saturday", "星期六"),
    }
}

fn week_start_index(day: WeekStart) -> i64 {
    match day {
        Monday => 0,
        Sunday => 1,
        Saturday => 2,
    }
}

fn week_start_at(idx: i64) -> WeekStart {
    if idx == 1 { return WeekStart.Sunday; }
    if idx == 2 { return WeekStart.Saturday; }
    WeekStart.Monday
}

// --- Fixed Buffer & Text Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
}

fn opt_eid(base: u64, idx: i64) -> u64 {
    kui_ui::eid_index(key(base, "select-opt"), idx)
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

fn buf256(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = utf8_clip(s, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn buf2048(s: const u8[:]) -> u8[..2048] {
    var out: u8[..2048] = [];
    let n = utf8_clip(s, 2048);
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

fn email_looks_valid(raw: const u8[:]) -> bool {
    let s = trim_ws(raw);
    if s.len < 3 { return false; }
    if s[0] == '@' || s[s.len - 1] == '@' { return false; }
    for b in s {
        if b == '@' { return true; }
    }
    false
}

fn point_in_bounds(b: kui_ui::Bounds, pt: kgpui::Point) -> bool {
    b.size.width > 0.0
        && b.size.height > 0.0
        && pt.x >= b.origin.x
        && pt.x <= b.origin.x + b.size.width
        && pt.y >= b.origin.y
        && pt.y <= b.origin.y + b.size.height
}

// --- ProfileValues Constructors, Builders & Methods ---

fn profile_default() -> ProfileValues {
    ProfileValues {
        first_name: buf128("Alex"),
        last_name: buf128("Morgan"),
        email: buf128("alex@acme.com"),
        has_role: false,
        role: [],
        timezone: buf64("Europe/Vienna"),
        week_start: WeekStart.Monday,
        context: [],
        has_avatar: false,
        avatar: [],
        has_password: false,
    }
}

fn profile_new(first_name: const u8[:], last_name: const u8[:], email: const u8[:]) -> ProfileValues {
    var pv = profile_default();
    pv.first_name = buf128(first_name);
    pv.last_name = buf128(last_name);
    pv.email = buf128(email);
    pv
}

fn with_role(pv: ProfileValues, role: const u8[:], has_role: bool = true) -> ProfileValues {
    var out = pv;
    if has_role && role.len > 0 {
        out.has_role = true;
        out.role = buf64(role);
    } else {
        out.has_role = false;
        out.role.resize(0);
    }
    out
}

fn with_timezone(pv: ProfileValues, timezone: const u8[:]) -> ProfileValues {
    var out = pv;
    out.timezone = buf64(timezone);
    out
}

fn with_week_start(pv: ProfileValues, week_start: WeekStart) -> ProfileValues {
    var out = pv;
    out.week_start = week_start;
    out
}

fn with_context(pv: ProfileValues, context: const u8[:]) -> ProfileValues {
    var out = pv;
    out.context = buf2048(context);
    out
}

fn with_avatar(pv: ProfileValues, avatar: const u8[:], has_avatar: bool = true) -> ProfileValues {
    var out = pv;
    if has_avatar && avatar.len > 0 {
        out.has_avatar = true;
        out.avatar = buf64(avatar);
    } else {
        out.has_avatar = false;
        out.avatar.resize(0);
    }
    out
}

fn with_has_password(pv: ProfileValues, has_password: bool) -> ProfileValues {
    var out = pv;
    out.has_password = has_password;
    out
}

fn full_name(pv: ProfileValues) -> u8[..260] {
    let first = trim_ws(pv.first_name);
    let last = trim_ws(pv.last_name);
    var out: u8[..260] = [];
    if first.len == 0 && last.len == 0 {
        out.append("Alex Morgan");
        return out;
    }
    if first.len > 0 && last.len == 0 {
        let n = utf8_clip(first, 260);
        out.append(first[0..n]);
        return out;
    }
    if first.len == 0 && last.len > 0 {
        let n = utf8_clip(last, 260);
        out.append(last[0..n]);
        return out;
    }
    let nf = utf8_clip(first, 128);
    out.append(first[0..nf]);
    out.push(' ');
    let nl = utf8_clip(last, 128);
    out.append(last[0..nl]);
    out
}

fn initials(pv: ProfileValues) -> u8[..4] {
    let full = pv.full_name();
    let init = kui::person_initials(full);
    if init.len == 0 {
        var fallback: u8[..4] = [];
        fallback.append("AM");
        return fallback;
    }
    init
}

fn is_valid(pv: ProfileValues) -> bool {
    let first = trim_ws(pv.first_name);
    first.len > 0
        && email_looks_valid(pv.email)
        && kui::utf8_char_count(pv.context) <= MAX_PERSONAL_CONTEXT_CHARS
}

fn profile_values_eq(a: const ProfileValues&, b: const ProfileValues&) -> bool {
    a.first_name == b.first_name
        && a.last_name == b.last_name
        && a.email == b.email
        && a.has_role == b.has_role
        && a.role == b.role
        && a.timezone == b.timezone
        && a.week_start == b.week_start
        && a.context == b.context
        && a.has_avatar == b.has_avatar
        && a.avatar == b.avatar
        && a.has_password == b.has_password
}

// --- Screen Constructor, Builders & Runtime API ---

fn sync_editors_from_draft(s: SettingsProfileScreen&) {
    s.first_ed.set_text(s.draft.first_name);
    s.last_ed.set_text(s.draft.last_name);
    s.email_ed.set_text(s.draft.email);
    s.email_ed.read_only = !s.email_editing;
    s.email_ed.disabled = !s.email_editing;
    kui::long_set_text(s.context_ed, s.draft.context);
}

fn new(id: const u8[:] = "settings-profile") -> SettingsProfileScreen {
    let base = kui_ui::eid_hash(id);
    var sh = kui::app_shell_new(id);
    kui::app_shell_apply_preset(sh, kui::AppShellPreset.Settings);
    sh = kui::app_shell_with_active(sh, 0);
    sh = kui::app_shell_with_work_area(sh, false, false);

    let init = profile_default();

    var first_ed = kui::Editor {
        id: key(base, "first-name"),
        mode: kui::InputMode.Single,
        placeholder: "Alex",
        ..
    };
    first_ed.set_text(init.first_name);

    var last_ed = kui::Editor {
        id: key(base, "last-name"),
        mode: kui::InputMode.Single,
        placeholder: "Morgan",
        ..
    };
    last_ed.set_text(init.last_name);

    var email_ed = kui::Editor {
        id: key(base, "email-ed"),
        mode: kui::InputMode.Single,
        placeholder: "alex@acme.com",
        read_only: true,
        disabled: true,
        ..
    };
    email_ed.set_text(init.email);

    let context_ed = kui::LongEditor {
        id: key(base, "context-ed"),
        mode: kui::InputMode.Multi,
        ..
    };

    let password_ed = kui::Editor {
        id: key(base, "pw-ed"),
        mode: kui::InputMode.Password,
        masked: true,
        disabled: true,
        ..
    };

    SettingsProfileScreen {
        id_str: id,
        shell: sh,
        standalone: false,
        loading: false,
        workspace: buf64("Acme"),
        saved: init,
        draft: init,
        avatar_cycle: 0,
        open_menu: OpenMenu.None,
        last_menu: OpenMenu.None,
        menu_highlight: 0,
        email_editing: false,
        password_open: false,
        password_draft: [],
        password_revealed: false,
        toast_msg: [],
        toast_timer: kui::ProToastTimer {},
        boot_at: -1.0,
        page_width: 720.0,
        last_viewport_w: 0.0,
        first_ed: first_ed,
        last_ed: last_ed,
        email_ed: email_ed,
        context_ed: context_ed,
        password_ed: password_ed,
        events: [],
    }
}

fn with_profile(s: SettingsProfileScreen, profile: ProfileValues) -> SettingsProfileScreen {
    var out = s;
    out.saved = profile;
    out.draft = profile;
    out.sync_editors_from_draft();
    out
}

fn with_workspace(s: SettingsProfileScreen, workspace: const u8[:]) -> SettingsProfileScreen {
    var out = s;
    out.workspace = buf64(workspace);
    out.shell = kui::app_shell_with_workspace(out.shell, workspace);
    out
}

fn with_loading(s: SettingsProfileScreen, loading: bool) -> SettingsProfileScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_standalone(s: SettingsProfileScreen, standalone: bool) -> SettingsProfileScreen {
    var out = s;
    out.standalone = standalone;
    out
}

fn profile(s: const SettingsProfileScreen&) -> ProfileValues {
    s.saved
}

fn workspace(s: const SettingsProfileScreen&) -> const u8[:] {
    s.workspace
}

fn draft(s: const SettingsProfileScreen&) -> ProfileValues {
    s.draft
}

fn is_dirty(s: const SettingsProfileScreen&) -> bool {
    !profile_values_eq(s.draft, s.saved)
}

fn is_loading(s: const SettingsProfileScreen&) -> bool {
    s.loading
}

fn set_loading(s: SettingsProfileScreen&, loading: bool) {
    s.loading = loading;
}

fn clear_events(s: SettingsProfileScreen&) {
    s.events.resize(0);
}

fn emit(s: SettingsProfileScreen&, ev: SettingsProfileEvent) {
    if s.events.len >= 16 {
        var next: SettingsProfileEvent[..16] = [];
        for i in 1..s.events.len { next.push(s.events[i]); }
        s.events = next;
    }
    s.events.push(ev);
}

fn show_toast(s: SettingsProfileScreen&, msg: const u8[:]) {
    s.toast_msg = buf128(msg);
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn select_role(s: SettingsProfileScreen&, role: const u8[:], has_role: bool = true, chinese: bool = false) {
    s.open_menu = OpenMenu.None;
    let next_has = has_role && role.len > 0;
    let next_role = if next_has { buf64(role) } else { buf64("") };
    if s.draft.has_role != next_has || s.draft.role != next_role {
        s.draft.has_role = next_has;
        s.draft.role = next_role;
        s.saved.has_role = next_has;
        s.saved.role = next_role;
        s.show_toast(if chinese { "职位角色已更新" } else { "Role updated" });
        s.emit(SettingsProfileEvent.Save { profile: s.saved });
    }
}

fn select_timezone(s: SettingsProfileScreen&, tz: const u8[:], chinese: bool = false) {
    let next_tz = buf64(tz);
    s.open_menu = OpenMenu.None;
    if s.draft.timezone != next_tz {
        s.draft.timezone = next_tz;
        s.saved.timezone = next_tz;
        s.show_toast(if chinese { "时区已更新" } else { "Timezone updated" });
        s.emit(SettingsProfileEvent.Save { profile: s.saved });
    }
}

fn select_week_start(s: SettingsProfileScreen&, day: WeekStart, chinese: bool = false) {
    s.open_menu = OpenMenu.None;
    if s.draft.week_start != day {
        s.draft.week_start = day;
        s.saved.week_start = day;
        s.show_toast(if chinese { "每周起始日已更新" } else { "Week start updated" });
        s.emit(SettingsProfileEvent.Save { profile: s.saved });
    }
}

fn upload_avatar(s: SettingsProfileScreen&, avatar: const u8[:], chinese: bool = false) {
    let av = buf64(avatar);
    s.draft.has_avatar = true;
    s.draft.avatar = av;
    s.saved.has_avatar = true;
    s.saved.avatar = av;
    s.show_toast(if chinese { "头像已更新" } else { "Profile picture updated" });
    s.emit(SettingsProfileEvent.Save { profile: s.saved });
}

fn remove_avatar(s: SettingsProfileScreen&, chinese: bool = false) {
    if s.draft.has_avatar || s.saved.has_avatar {
        s.draft.has_avatar = false;
        s.draft.avatar.resize(0);
        s.saved.has_avatar = false;
        s.saved.avatar.resize(0);
        s.show_toast(if chinese { "已移除头像" } else { "Profile picture removed" });
        s.emit(SettingsProfileEvent.Save { profile: s.saved });
    }
}

fn set_draft_identity(s: SettingsProfileScreen&, first_name: const u8[:], last_name: const u8[:], context: const u8[:]) {
    s.draft.first_name = buf128(first_name);
    s.draft.last_name = buf128(last_name);
    s.draft.context = buf2048(context);
    s.first_ed.set_text(s.draft.first_name);
    s.last_ed.set_text(s.draft.last_name);
    kui::long_set_text(s.context_ed, s.draft.context);
}

fn save_password(s: SettingsProfileScreen&, password: const u8[:], chinese: bool = false) -> bool {
    if kui::utf8_char_count(password) < 8 {
        return false;
    }
    s.draft.has_password = true;
    s.saved.has_password = true;
    s.password_open = false;
    s.password_draft.resize(0);
    s.password_ed.set_text("");
    s.password_ed.disabled = true;
    s.show_toast(if chinese { "密码已更新" } else { "Password updated" });
    s.emit(SettingsProfileEvent.PasswordUpdated);
    s.emit(SettingsProfileEvent.Save { profile: s.saved });
    true
}

fn commit_save(s: SettingsProfileScreen&, chinese: bool = false) -> bool {
    if !s.draft.is_valid() {
        return false;
    }
    let trimmed_first = buf128(trim_ws(s.draft.first_name));
    let trimmed_last = buf128(trim_ws(s.draft.last_name));
    let trimmed_email = buf128(trim_ws(s.draft.email));
    s.draft.first_name = trimmed_first;
    s.draft.last_name = trimmed_last;
    s.draft.email = trimmed_email;
    s.first_ed.set_text(s.draft.first_name);
    s.last_ed.set_text(s.draft.last_name);
    s.email_ed.set_text(s.draft.email);
    if s.email_editing {
        s.email_editing = false;
        s.email_ed.read_only = true;
        s.email_ed.disabled = true;
        s.email_ed.select_all = false;
    }
    if profile_values_eq(s.draft, s.saved) {
        return false;
    }
    s.saved = s.draft;
    s.show_toast(if chinese { "个人资料已保存" } else { "Profile saved" });
    s.emit(SettingsProfileEvent.Save { profile: s.saved });
    true
}

fn discard_changes(s: SettingsProfileScreen&) {
    s.draft = s.saved;
    s.email_editing = false;
    s.sync_editors_from_draft();
}

// --- Combobox Menu Helpers ---

fn menu_len(which: OpenMenu) -> i64 {
    match which {
        Role => role_count(),
        Timezone => timezone_count(),
        WeekStart => 3,
        None => 0,
    }
}

fn menu_key_id(which: OpenMenu) -> i64 {
    match which {
        Role => 1,
        Timezone => 2,
        WeekStart => 3,
        None => 0,
    }
}

fn toggle_menu(s: SettingsProfileScreen&, which: OpenMenu) {
    if s.open_menu == which {
        s.open_menu = OpenMenu.None;
    } else {
        s.open_menu = which;
        s.last_menu = which;
        match which {
            Role => {
                let idx = if s.draft.has_role { role_index_of(s.draft.role) } else { -1 };
                s.menu_highlight = if idx >= 0 { idx } else { 0 };
            },
            Timezone => {
                let idx = timezone_index_of(s.draft.timezone);
                s.menu_highlight = if idx >= 0 { idx } else { 0 };
            },
            WeekStart => {
                s.menu_highlight = week_start_index(s.draft.week_start);
            },
            None => {
                s.menu_highlight = 0;
            },
        }
    }
}

fn confirm_menu_choice(s: SettingsProfileScreen&, which: OpenMenu, idx: i64, chinese: bool) {
    match which {
        Role => {
            if idx >= 0 && idx < role_count() {
                s.select_role(role_en(idx), true, chinese);
            }
        },
        Timezone => {
            if idx >= 0 && idx < timezone_count() {
                s.select_timezone(timezone_option(idx), chinese);
            }
        },
        WeekStart => {
            if idx >= 0 && idx < 3 {
                s.select_week_start(week_start_at(idx), chinese);
            }
        },
        None => {},
    }
}

// --- Per-Frame Input & Event Processing ---

fn ensure_editor_ids(s: SettingsProfileScreen&, base: u64) {
    let fn_id = key(base, "first-name");
    if s.first_ed.id != fn_id {
        s.first_ed.id = fn_id;
        s.first_ed.mode = kui::InputMode.Single;
        s.first_ed.set_text(s.draft.first_name);
    }
    let ln_id = key(base, "last-name");
    if s.last_ed.id != ln_id {
        s.last_ed.id = ln_id;
        s.last_ed.mode = kui::InputMode.Single;
        s.last_ed.set_text(s.draft.last_name);
    }
    let em_id = key(base, "email-ed");
    if s.email_ed.id != em_id {
        s.email_ed.id = em_id;
        s.email_ed.mode = kui::InputMode.Single;
        s.email_ed.set_text(s.draft.email);
    }
    let ctx_id = key(base, "context-ed");
    if s.context_ed.id != ctx_id {
        s.context_ed.id = ctx_id;
        s.context_ed.mode = kui::InputMode.Multi;
        kui::long_set_text(s.context_ed, s.draft.context);
    }
    let pw_id = key(base, "pw-ed");
    if s.password_ed.id != pw_id {
        s.password_ed.id = pw_id;
        s.password_ed.mode = kui::InputMode.Password;
        s.password_ed.set_text(s.password_draft);
    }
    s.email_ed.read_only = !s.email_editing;
    s.email_ed.disabled = !s.email_editing;
    s.password_ed.masked = !s.password_revealed;
    s.password_ed.disabled = !s.password_open;
}

fn update(s: SettingsProfileScreen&, ui: kui_ui::Ui&, base: u64) {
    if s.boot_at < 0.0 {
        s.boot_at = kui_ui::now_secs();
    }
    s.ensure_editor_ids(base);

    if s.loading {
        return;
    }

    // 1. Process persistent text editors BEFORE button clicks so a Return-activated
    //    button (e.g. Change email / Add password) never double-submits the newly focused editor.
    let fn_ev = kui::edit_input(s.first_ed, ui);
    if fn_ev == kui::EditEvent.Changed {
        s.draft.first_name = buf128(s.first_ed.value);
    } else if fn_ev == kui::EditEvent.Submitted {
        s.draft.first_name = buf128(s.first_ed.value);
        let _ = s.commit_save(ui.chinese);
    }

    let ln_ev = kui::edit_input(s.last_ed, ui);
    if ln_ev == kui::EditEvent.Changed {
        s.draft.last_name = buf128(s.last_ed.value);
    } else if ln_ev == kui::EditEvent.Submitted {
        s.draft.last_name = buf128(s.last_ed.value);
        let _ = s.commit_save(ui.chinese);
    }

    let em_ev = kui::edit_input(s.email_ed, ui);
    if em_ev == kui::EditEvent.Changed {
        s.draft.email = buf128(s.email_ed.value);
    } else if em_ev == kui::EditEvent.Submitted {
        s.draft.email = buf128(s.email_ed.value);
        let _ = s.commit_save(ui.chinese);
    }

    let ctx_ev = kui::long_edit_input(s.context_ed, ui, false);
    if ctx_ev == kui::EditEvent.Changed {
        s.draft.context = buf2048(s.context_ed.value);
    }

    var pw_esc_consumed = false;
    let pw_ev = kui::edit_input(s.password_ed, ui);
    if pw_ev == kui::EditEvent.Changed {
        s.password_draft = buf256(s.password_ed.value);
    } else if pw_ev == kui::EditEvent.Submitted {
        let _ = s.save_password(s.password_ed.value, ui.chinese);
    } else if pw_ev == kui::EditEvent.Cancelled && s.password_open {
        s.password_open = false;
        s.password_draft.resize(0);
        s.password_ed.set_text("");
        s.password_ed.disabled = true;
        ui.clear_focus();
        pw_esc_consumed = true;
    }

    // 2. Combobox & page-level keyboard shortcuts (Down/Up/Return/Escape, Cmd/Ctrl+S)
    let shell_overlay_open = s.shell.cmd_open || s.shell.ws_menu_open || s.shell.user_menu_open || s.shell.mobile_side_open;
    var menu_key_handled = false;
    var esc_consumed = pw_esc_consumed;
    for i in 0..ui.events.len {
        let ev = ui.events[i];
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            let cmd = ev.meta || ev.ctrl;
            if s.open_menu != OpenMenu.None {
                let cnt = max(1, menu_len(s.open_menu));
                if k == "Down" || k == "ArrowDown" {
                    s.menu_highlight = (s.menu_highlight + 1) % cnt;
                    menu_key_handled = true;
                } else if k == "Up" || k == "ArrowUp" {
                    s.menu_highlight = (s.menu_highlight + cnt - 1) % cnt;
                    menu_key_handled = true;
                } else if k == "Return" || k == "Enter" {
                    s.confirm_menu_choice(s.open_menu, s.menu_highlight, ui.chinese);
                    menu_key_handled = true;
                } else if k == "Escape" {
                    s.open_menu = OpenMenu.None;
                    menu_key_handled = true;
                    esc_consumed = true;
                }
            } else if cmd && (k == "s" || k == "S") {
                let _ = s.commit_save(ui.chinese);
            } else if k == "Escape" && !esc_consumed && !shell_overlay_open && s.password_open {
                s.password_open = false;
                s.password_draft.resize(0);
                s.password_ed.set_text("");
                s.password_ed.disabled = true;
                if ui.is_focused(s.password_ed.id) { ui.clear_focus(); }
                esc_consumed = true;
            }
        }
    }

    // 3. Combobox popover option hover, option click, and outside-backdrop click
    let role_trg_eid = key(base, "role-select");
    let tz_trg_eid = key(base, "tz-select");
    let week_trg_eid = key(base, "week-select");
    let scrim_eid = key(base, "select-scrim");

    if s.open_menu != OpenMenu.None {
        let cnt = menu_len(s.open_menu);
        let moved = ui.has_mouse_move();
        for idx in 0..cnt {
            let oid = opt_eid(base, idx);
            if moved && ui.is_hovered(oid) {
                s.menu_highlight = idx;
            }
            if ui.was_clicked(oid) {
                s.confirm_menu_choice(s.open_menu, idx, ui.chinese);
                menu_key_handled = true;
                break;
            }
        }
        if !menu_key_handled && ui.was_clicked(scrim_eid) {
            let role_b = ui.bounds_of(role_trg_eid);
            let tz_b = ui.bounds_of(tz_trg_eid);
            let week_b = ui.bounds_of(week_trg_eid);
            if point_in_bounds(role_b, ui.mouse_pos) && s.open_menu != OpenMenu.Role {
                s.toggle_menu(OpenMenu.Role);
            } else if point_in_bounds(tz_b, ui.mouse_pos) && s.open_menu != OpenMenu.Timezone {
                s.toggle_menu(OpenMenu.Timezone);
            } else if point_in_bounds(week_b, ui.mouse_pos) && s.open_menu != OpenMenu.WeekStart {
                s.toggle_menu(OpenMenu.WeekStart);
            } else {
                s.open_menu = OpenMenu.None;
            }
            menu_key_handled = true;
        }
    }

    if !menu_key_handled {
        if ui.was_clicked(role_trg_eid) {
            s.toggle_menu(OpenMenu.Role);
        } else if ui.was_clicked(tz_trg_eid) {
            s.toggle_menu(OpenMenu.Timezone);
        } else if ui.was_clicked(week_trg_eid) {
            s.toggle_menu(OpenMenu.WeekStart);
        }
    }

    // 4. Input container padding clicks -> focus corresponding editor
    if ui.was_clicked(key(base, "first-name-box")) {
        ui.set_focus(s.first_ed.id, false);
    }
    if ui.was_clicked(key(base, "last-name-box")) {
        ui.set_focus(s.last_ed.id, false);
    }
    if s.email_editing && ui.was_clicked(key(base, "email-box")) {
        ui.set_focus(s.email_ed.id, false);
    }
    if ui.was_clicked(key(base, "context-box")) {
        ui.set_focus(s.context_ed.id, false);
    }
    if s.password_open && ui.was_clicked(key(base, "password-box")) {
        ui.set_focus(s.password_ed.id, false);
    }

    // 5. Learn more, Avatar upload/remove, Email change/save, Password drawer, Dirty bar
    if ui.was_clicked(key(base, "learn-more")) {
        s.show_toast(kui::tr(
            ui,
            "Profile details sync across every workspace you belong to.",
            "个人资料会自动同步至你加入的所有工作区。",
        ));
        s.emit(SettingsProfileEvent.LearnMore);
    }

    if ui.was_clicked(key(base, "upload-avatar")) {
        let preset = avatar_preset_name(s.avatar_cycle);
        s.avatar_cycle += 1;
        s.upload_avatar(preset, ui.chinese);
    }
    if ui.was_clicked(key(base, "remove-avatar")) {
        s.remove_avatar(ui.chinese);
    }

    if ui.was_clicked(key(base, "change-email")) {
        s.email_editing = true;
        s.email_ed.read_only = false;
        s.email_ed.disabled = false;
        s.email_ed.select_all = true;
        s.email_ed.cursor = s.email_ed.value.len;
        ui.set_focus(s.email_ed.id, false);
    } else if ui.was_clicked(key(base, "save-email")) {
        if !s.commit_save(ui.chinese) {
            s.email_editing = false;
            s.email_ed.read_only = true;
            s.email_ed.disabled = true;
            s.email_ed.select_all = false;
        }
    }

    if ui.was_clicked(key(base, "toggle-password-btn")) {
        s.password_open = !s.password_open;
        s.password_ed.disabled = !s.password_open;
        if s.password_open {
            ui.set_focus(s.password_ed.id, false);
        } else if ui.is_focused(s.password_ed.id) {
            ui.clear_focus();
        }
    }
    if ui.was_clicked(key(base, "reveal-password")) {
        s.password_revealed = !s.password_revealed;
        s.password_ed.masked = !s.password_revealed;
    }
    if ui.was_clicked(key(base, "cancel-password")) {
        s.password_open = false;
        s.password_draft.resize(0);
        s.password_ed.set_text("");
        s.password_ed.disabled = true;
        if ui.is_focused(s.password_ed.id) { ui.clear_focus(); }
    }
    if ui.was_clicked(key(base, "save-password")) {
        let pw_copy = s.password_draft;
        let _ = s.save_password(pw_copy, ui.chinese);
    }

    if ui.was_clicked(key(base, "discard-btn")) {
        s.discard_changes();
    }
    if ui.was_clicked(key(base, "save-btn")) {
        let _ = s.commit_save(ui.chinese);
    }
}

// --- Shared UI Building Helpers (Compiler-Safe Extracted Builders) ---

fn sp_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label_txt: const u8[:],
    style_kind: kui::ProBtnStyle,
    has_icon: bool = false,
    icon: kui::ProIcon = kui::ProIcon.Upload,
    p: kui::ProPalette = kui::ProPalette { .. },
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

fn render_avatar(s: const SettingsProfileScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let inits = s.draft.initials();
    let full = s.draft.full_name();

    let inner = if !s.draft.has_avatar {
        kui_ui::div(ui)
            .size_full()
            .rounded_full()
            .bg(p.accent_soft)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, inits).text_size(13.0).font_medium().text_color(p.accent_info))
    } else if s.draft.avatar == "emerald" {
        kui_ui::div(ui)
            .size_full()
            .rounded_full()
            .bg(p.green_soft)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, inits).text_size(13.0).font_medium().text_color(p.green_ink))
    } else if s.draft.avatar == "amber" {
        kui_ui::div(ui)
            .size_full()
            .rounded_full()
            .bg(p.amber_soft)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, inits).text_size(13.0).font_medium().text_color(p.amber_ink))
    } else if s.draft.avatar == "violet" {
        kui_ui::div(ui)
            .size_full()
            .rounded_full()
            .bg(p.purple.opacity(0.16))
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui_ui::text_el(ui, inits).text_size(13.0).font_medium().text_color(p.purple))
    } else {
        kui::pro_person_avatar(ui, full, 40.0, false)
    };

    var wrap = kui_ui::div(ui)
        .relative()
        .size(40.0)
        .flex_none()
        .child(inner);

    if s.draft.has_avatar {
        let rm_eid = key(base, "remove-avatar");
        let rm_hov = ui.is_hovered(rm_eid);
        wrap = wrap.child(
            kui_ui::div(ui)
                .id_u64(rm_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Remove profile picture", "移除个人头像"))
                .tab_index(0)
                .absolute()
                .top(-3.0)
                .right(-3.0)
                .size(18.0)
                .rounded_full()
                .bg(p.card)
                .border_1()
                .border_color(if rm_hov { p.ink } else { p.line_strong })
                .focus_ring(p.focus)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.muted)),
        );
    }
    wrap
}

fn render_select_trigger(
    s: const SettingsProfileScreen&,
    ui: kui_ui::Ui&,
    eid: u64,
    aria: const u8[:],
    has_lead_icon: bool,
    lead_icon: kui::ProIcon,
    value_text: const u8[:],
    is_placeholder: bool,
    which: OpenMenu,
    narrow: bool,
    input_surface: kgpui::Hsla,
    input_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El {
    let is_open = s.open_menu == which;
    let hov = ui.is_hovered(eid);
    let border_c = if is_open || hov { p.line_strong } else { input_border };
    let chevron = if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown };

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
    if narrow {
        trig = trig.w_full();
    } else {
        trig = trig.w(240.0).flex_none();
    }
    if has_lead_icon {
        trig = trig.child(kui::pro_icon(ui, lead_icon, 15.0, p.muted));
    }
    trig.child(
        kui_ui::text_el(ui, value_text)
            .flex_1()
            .min_w_0()
            .truncate()
            .text_size(13.0)
            .text_color(if is_placeholder { p.faint } else { p.ink })
            .whitespace_nowrap(),
    )
    .child(kui::pro_icon(ui, chevron, 14.0, p.muted))
}

fn render_menu_option(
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
        .px_pad(8.0)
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

fn render_open_dropdown(
    s: const SettingsProfileScreen&,
    ui: kui_ui::Ui&,
    base: u64,
    which: OpenMenu,
    is_open: bool,
    pop_amt: f32,
    p: kui::ProPalette,
) -> kui_ui::El {
    let trg_eid = match which {
        Role => key(base, "role-select"),
        Timezone => key(base, "tz-select"),
        WeekStart => key(base, "week-select"),
        None => key(base, "role-select"),
    };
    let anchor = ui.bounds_of(trg_eid);
    let menu_w = max(200.0, anchor.size.width);
    let cnt = menu_len(which);
    let est_h: f32 = min(280.0, cnt * 32.0 + 8.0);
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
        .max_h(272.0)
        .overflow_y_scroll()
        .flex_col()
        .gap(1.0);
    if is_open {
        list = list.id_u64(key(base, "select-listbox")).role(kgpui::Role.ListBox);
    }

    match which {
        Role => {
            for idx in 0..8 {
                let sel = s.draft.has_role && s.draft.role == role_en(idx);
                list = list.child(render_menu_option(
                    ui,
                    opt_eid(base, idx),
                    is_open,
                    role_option_tr(ui, idx),
                    sel,
                    s.menu_highlight == idx,
                    p,
                ));
            }
        },
        Timezone => {
            for idx in 0..8 {
                let tz = timezone_option(idx);
                let sel = s.draft.timezone == tz;
                list = list.child(render_menu_option(
                    ui,
                    opt_eid(base, idx),
                    is_open,
                    tz,
                    sel,
                    s.menu_highlight == idx,
                    p,
                ));
            }
        },
        WeekStart => {
            let days = week_start_all();
            for idx in 0..3 {
                let day = days[idx];
                let sel = s.draft.week_start == day;
                list = list.child(render_menu_option(
                    ui,
                    opt_eid(base, idx),
                    is_open,
                    day.label_tr(ui),
                    sel,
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
        .rounded(10.0)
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

// --- Loading Skeleton (Exact 1:1 Port of settings_profile.rs:1140-1327) ---

fn render_skel_profile_row(ui: kui_ui::Ui&, idx: i64, field_w: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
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
        .child(kui::pro_skeleton_bar_shimmer(ui, 78.0 + idx * 14.0, 12.0, 4.0, phase + 0.24 + idx * 0.06))
        .child(kui::pro_skeleton_bar_shimmer(ui, field_w, 32.0, 7.0, phase + 0.28 + idx * 0.06))
}

fn render_skel_time_row(ui: kui_ui::Ui&, idx: i64, field_w: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(10.0)
        .pl(16.0)
        .pr(12.0)
        .flex_row()
        .items_center()
        .justify_between()
        .child(kui::pro_skeleton_bar_shimmer(ui, 88.0 + idx * 18.0, 12.0, 4.0, phase + 0.58 + idx * 0.06))
        .child(kui::pro_skeleton_bar_shimmer(ui, field_w, 32.0, 7.0, phase + 0.62 + idx * 0.06));
    if idx > 0 {
        row = row.border_t_1().border_color(p.line);
    }
    row
}

fn render_loading_skeleton(ui: kui_ui::Ui&, base: u64, narrow: bool, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let field_w: f32 = if narrow { 210.0 } else { 240.0 };
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };

    var prof_card = kui_ui::div(ui)
        .mt(16.0)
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
                .child(
                    kui_ui::div(ui)
                        .flex_col()
                        .gap(6.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 96.0, 12.0, 4.0, phase + 0.10))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 156.0, 10.0, 4.0, phase + 0.14)),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_skeleton_bar_shimmer(ui, 40.0, 40.0, 20.0, phase + 0.18))
                        .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 28.0, 6.0, phase + 0.22)),
                ),
        );
    for idx in 0..4 {
        prof_card = prof_card.child(render_skel_profile_row(ui, idx, field_w, phase, p));
    }

    var time_card = kui_ui::div(ui)
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();
    for idx in 0..2 {
        time_card = time_card.child(render_skel_time_row(ui, idx, field_w, phase, p));
    }

    kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Profile", "个人资料"))
                .text_size(24.0)
                .line_height(32.0)
                .font_medium()
                .text_color(p.strong),
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Manage your personal details.", "管理你的个人信息。"))
                .mt(4.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.text),
        )
        .child(
            kui_ui::div(ui)
                .mt(24.0)
                .h(40.0)
                .px_pad(12.0)
                .rounded(10.0)
                .bg(frame_bg)
                .border_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 15.0, 15.0, 8.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 180.0 } else { 260.0 }, 12.0, 4.0, phase + 0.06)),
        )
        .child(prof_card)
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 116.0, 14.0, 4.0, phase + 0.50))
                .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 200.0 } else { 240.0 }, 12.0, 4.0, phase + 0.54)),
        )
        .child(time_card)
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .gap(12.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 112.0, 14.0, 4.0, phase + 0.72))
                .child(kui::pro_skeleton_bar_shimmer(ui, 760.0, 64.0, 8.0, phase + 0.76).w_full()),
        )
        .child(
            kui_ui::div(ui)
                .mt(24.0)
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
                        .child(kui::pro_skeleton_bar_shimmer(ui, 76.0, 12.0, 4.0, phase + 0.80))
                        .child(kui::pro_skeleton_bar_shimmer(ui, if narrow { 160.0 } else { 210.0 }, 10.0, 4.0, phase + 0.84)),
                )
                .child(kui::pro_skeleton_bar_shimmer(ui, 98.0, 28.0, 6.0, phase + 0.88)),
        )
}

// --- Card Row Layout Helper ---

fn card_row_container(ui: kui_ui::Ui&, narrow: bool, border_top: bool, p: kui::ProPalette) -> kui_ui::El {
    var row = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(if narrow { 12.0 } else { 10.0 })
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 });
    if border_top {
        row = row.border_t_1().border_color(p.line);
    }
    if narrow {
        row.flex_col().items_stretch().gap(10.0)
    } else {
        row.flex_row().items_center().justify_between().gap(24.0)
    }
}

// --- Page Renderer ---

fn render_page(s: SettingsProfileScreen&, ui: kui_ui::Ui&, base: u64, fallback_w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let page_root_eid = key(base, "page-root");

    let measured_w = ui.bounds_of(page_root_eid).size.width;
    let viewport_changed = abs(ui.viewport_w - s.last_viewport_w) > 0.5;
    let page_w: f32 = if !viewport_changed && measured_w > 1.0 { measured_w } else { fallback_w };
    s.page_width = page_w;
    s.last_viewport_w = ui.viewport_w;

    let narrow = page_w < 600.0;
    let pad_x: f32 = if narrow { 16.0 } else if page_w < 860.0 { 24.0 } else { 32.0 };
    let pad_top: f32 = if narrow && s.standalone { 32.0 } else { 46.0 };

    if s.loading && !reduced {
        ui.request_animation_frame();
    }
    let elapsed_s = max(0.0, (kui_ui::now_secs() - s.boot_at) as f32);
    let raw_phase = elapsed_s * 0.75;
    let phase: f32 = if reduced { 0.25 } else { raw_phase - (raw_phase as i64) };

    let dirty = !s.loading && s.is_dirty();
    let scroll_pb = kui::pro_spring_f32(
        ui,
        key(base, "scroll-pb"),
        if dirty { 88.0 } else { 56.0 },
        0.22,
    );

    let input_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let readonly_surface = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
    let input_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };

    let body = if s.loading {
        render_loading_skeleton(ui, base, narrow, phase, p)
    } else {
        let fn_focused = ui.is_focused(s.first_ed.id);
        let ln_focused = ui.is_focused(s.last_ed.id);
        let em_focused = ui.is_focused(s.email_ed.id) && s.email_editing;
        let ctx_focused = ui.is_focused(s.context_ed.id);
        let pw_focused = ui.is_focused(s.password_ed.id) && s.password_open;

        let fn_invalid = trim_ws(s.draft.first_name).len == 0;
        let em_invalid = !email_looks_valid(s.draft.email);
        let ctx_chars = kui::utf8_char_count(s.draft.context);
        let ctx_over = ctx_chars > MAX_PERSONAL_CONTEXT_CHARS;

        // Header + Learn more link
        let learn_eid = key(base, "learn-more");
        let learn_hov = ui.is_hovered(learn_eid);
        let learn_more = kui_ui::div(ui)
            .id_u64(learn_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Learn more", "了解更多"))
            .tab_index(0)
            .border_b_1()
            .border_color(if learn_hov { p.ink } else { p.line_strong })
            .focus_ring(p.focus)
            .cursor_pointer()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多"))
                    .text_size(13.0)
                    .line_height(18.0)
                    .text_color(if learn_hov { p.ink } else { p.text })
                    .whitespace_nowrap(),
            );

        // Info banner (.ui-sp-note)
        let note_banner = kui_ui::div(ui)
            .w_full()
            .mt(24.0)
            .py_pad(10.0)
            .px_pad(12.0)
            .rounded(10.0)
            .bg(frame_bg)
            .border_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui::pro_svg(ui, INFO_CIRCLE_SVG, 15.0, 24.0, p.muted))
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Changes to your profile apply to all of your workspaces.",
                        "对个人资料的修改将应用于你所在的全部工作区。",
                    ),
                )
                .flex_1()
                .min_w_0()
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.text),
            );

        // Profile Card Rows
        let row_avatar = card_row_container(ui, narrow, false, p)
            .child(
                kui_ui::div(ui)
                    .min_w_0()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Profile picture", "个人头像"))
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(ui, "PNG, JPEG or GIF, under 10 MB", "支持 PNG、JPEG 或 GIF，小于 10 MB"),
                        )
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted),
                    ),
            )
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(render_avatar(s, ui, base, p))
                    .child(sp_btn(
                        ui,
                        key(base, "upload-avatar"),
                        kui::tr(ui, "Upload", "上传"),
                        kui::ProBtnStyle.Secondary,
                        true,
                        kui::ProIcon.Upload,
                        p,
                    )),
            );

        let fn_box_eid = key(base, "first-name-box");
        let fn_hov = ui.is_hovered(fn_box_eid) || ui.is_hovered(s.first_ed.id);
        var fn_box = kui_ui::div(ui)
            .id_u64(fn_box_eid)
            .h(32.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(input_surface)
            .border_1()
            .border_color(if fn_invalid {
                p.red.opacity(0.65)
            } else if fn_focused {
                p.focus
            } else if fn_hov {
                p.line_strong
            } else {
                input_border
            })
            .flex_row()
            .items_center()
            .child(kui::input_line(ui, s.first_ed, "Alex", 13.0, 30.0, p.ink, p.faint, p.accent_soft));
        if narrow { fn_box = fn_box.w_full(); } else { fn_box = fn_box.w(240.0).flex_none(); }

        let row_first_name = card_row_container(ui, narrow, true, p)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "First name", "名字"))
                    .text_size(13.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong),
            )
            .child(fn_box);

        let ln_box_eid = key(base, "last-name-box");
        let ln_hov = ui.is_hovered(ln_box_eid) || ui.is_hovered(s.last_ed.id);
        var ln_box = kui_ui::div(ui)
            .id_u64(ln_box_eid)
            .h(32.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(input_surface)
            .border_1()
            .border_color(if ln_focused {
                p.focus
            } else if ln_hov {
                p.line_strong
            } else {
                input_border
            })
            .flex_row()
            .items_center()
            .child(kui::input_line(ui, s.last_ed, "Morgan", 13.0, 30.0, p.ink, p.faint, p.accent_soft));
        if narrow { ln_box = ln_box.w_full(); } else { ln_box = ln_box.w(240.0).flex_none(); }

        let row_last_name = card_row_container(ui, narrow, true, p)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Last name", "姓"))
                    .text_size(13.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong),
            )
            .child(ln_box);

        let role_text: const u8[:] = if s.draft.has_role && s.draft.role.len > 0 {
            role_display_tr(ui, s.draft.role)
        } else {
            kui::tr(ui, "Choose your role", "选择你的角色")
        };
        let role_is_ph = !s.draft.has_role || s.draft.role.len == 0;
        let role_trigger = render_select_trigger(
            s,
            ui,
            key(base, "role-select"),
            kui::tr(ui, "Role", "职位角色"),
            false,
            kui::ProIcon.User,
            role_text,
            role_is_ph,
            OpenMenu.Role,
            narrow,
            input_surface,
            input_border,
            p,
        );

        let row_role = card_row_container(ui, narrow, true, p)
            .child(
                kui_ui::div(ui)
                    .min_w_0()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Role", "职位角色"))
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong),
                    )
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(ui, "Helps tailor suggestions to your work", "帮助根据你的工作内容优化建议"),
                        )
                        .text_size(12.0)
                        .line_height(16.0)
                        .text_color(p.muted),
                    ),
            )
            .child(role_trigger);

        let email_box_eid = key(base, "email-box");
        let email_bg = if s.email_editing { input_surface } else { readonly_surface };
        let email_border = if em_invalid && s.email_editing {
            p.red.opacity(0.65)
        } else if em_focused && s.email_editing {
            p.focus
        } else if s.email_editing {
            input_border
        } else {
            p.line
        };
        var email_input_wrap = kui_ui::div(ui)
            .id_u64(email_box_eid)
            .h(32.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(email_bg)
            .border_1()
            .border_color(email_border)
            .flex_row()
            .items_center()
            .child(kui::input_line(ui, s.email_ed, "alex@acme.com", 13.0, 30.0, p.ink, p.faint, p.accent_soft));
        if narrow {
            email_input_wrap = email_input_wrap.flex_1().min_w_0();
        } else {
            email_input_wrap = email_input_wrap.w(200.0).flex_none();
        }

        let email_action_btn = if s.email_editing {
            sp_btn(ui, key(base, "save-email"), kui::tr(ui, "Save", "保存"), kui::ProBtnStyle.Primary, false, kui::ProIcon.Upload, p)
        } else {
            sp_btn(ui, key(base, "change-email"), kui::tr(ui, "Change", "修改"), kui::ProBtnStyle.Secondary, false, kui::ProIcon.Upload, p)
        };
        var email_ctrl_row = kui_ui::div(ui)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(email_input_wrap)
            .child(email_action_btn);
        if narrow { email_ctrl_row = email_ctrl_row.w_full(); }

        let row_email = card_row_container(ui, narrow, true, p)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Email", "电子邮箱"))
                    .text_size(13.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong),
            )
            .child(email_ctrl_row);

        let profile_card = kui_ui::div(ui)
            .id_u64(key(base, "profile-card"))
            .role(kgpui::Role.Region)
            .aria_label(kui::tr(ui, "Profile", "个人资料"))
            .w_full()
            .mt(16.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .child(row_avatar)
            .child(row_first_name)
            .child(row_last_name)
            .child(row_role)
            .child(row_email);

        // Section 2: Time preferences
        let tz_trigger = render_select_trigger(
            s,
            ui,
            key(base, "tz-select"),
            kui::tr(ui, "Timezone", "时区"),
            true,
            kui::ProIcon.Globe,
            s.draft.timezone,
            false,
            OpenMenu.Timezone,
            narrow,
            input_surface,
            input_border,
            p,
        );
        let week_trigger = render_select_trigger(
            s,
            ui,
            key(base, "week-select"),
            kui::tr(ui, "Start week on", "每周起始日"),
            true,
            kui::ProIcon.Calendar,
            s.draft.week_start.label_tr(ui),
            false,
            OpenMenu.WeekStart,
            narrow,
            input_surface,
            input_border,
            p,
        );

        let time_section = kui_ui::div(ui)
            .w_full()
            .mt(36.0)
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Time preferences", "时间偏好"))
                    .text_size(14.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong),
            )
            .child(
                kui_ui::text_el(
                    ui,
                    kui::tr(ui, "Used for reminders, schedules and reports.", "用于提醒、定时任务与统计报表。"),
                )
                .mt(2.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.muted),
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(key(base, "time-card"))
                    .role(kgpui::Role.Region)
                    .aria_label(kui::tr(ui, "Time preferences", "时间偏好"))
                    .w_full()
                    .mt(12.0)
                    .rounded(12.0)
                    .bg(p.card)
                    .border_1()
                    .border_color(p.line)
                    .flex_col()
                    .child(
                        card_row_container(ui, narrow, false, p)
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Timezone", "时区"))
                                    .text_size(13.0)
                                    .line_height(20.0)
                                    .font_medium()
                                    .text_color(p.strong),
                            )
                            .child(tz_trigger),
                    )
                    .child(
                        card_row_container(ui, narrow, true, p)
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Start week on", "每周起始日"))
                                    .text_size(13.0)
                                    .line_height(20.0)
                                    .font_medium()
                                    .text_color(p.strong),
                            )
                            .child(week_trigger),
                    ),
            );

        // Section 3: Personal context (500-char limit via LongEditor)
        let ctx_box_eid = key(base, "context-box");
        let ctx_hov = ui.is_hovered(ctx_box_eid) || ui.is_hovered(s.context_ed.id);
        let ctx_border = if ctx_over {
            p.red.opacity(0.65)
        } else if ctx_focused {
            p.focus
        } else if ctx_hov {
            p.line_strong
        } else {
            input_border
        };
        let ctx_ph = kui::tr(
            ui,
            "E.g. I lead product at a small team, prefer short answers and write in British English.",
            "例如：我在小型团队负责产品，偏好简短回答，习惯使用地道专业表达。",
        );
        var ctx_err_col = kui_ui::div(ui).flex_1().min_w_0();
        if ctx_over {
            ctx_err_col = ctx_err_col.child(
                kui_ui::text_el(
                    ui,
                    kui::tr(
                        ui,
                        "Personal context is over the 500-character limit.",
                        "个人背景已超出 500 字上限。",
                    ),
                )
                .text_size(12.0)
                .line_height(16.0)
                .text_color(p.red_ink),
            );
        }
        let ctx_count_color = if ctx_over {
            p.red
        } else if ctx_chars == MAX_PERSONAL_CONTEXT_CHARS {
            p.muted
        } else {
            p.faint
        };

        let personal_ctx_section = kui_ui::div(ui)
            .w_full()
            .mt(36.0)
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Personal context", "个人背景"))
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
                        "Describe what you do and how you work, so the assistant can adapt to you.",
                        "描述你的职责与工作习惯，让助手更好地配合你。",
                    ),
                )
                .mt(2.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.muted),
            )
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .mt(12.0)
                    .flex_col()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(ctx_box_eid)
                            .w_full()
                            .h(64.0)
                            .py_pad(7.0)
                            .px_pad(10.0)
                            .rounded(8.0)
                            .bg(input_surface)
                            .border_1()
                            .border_color(ctx_border)
                            .flex_col()
                            .child(kui::long_input_multi(
                                ui,
                                s.context_ed,
                                ctx_ph,
                                13.0,
                                19.0,
                                48.0,
                                48.0,
                                p.ink,
                                p.faint,
                                p.accent_soft,
                            )),
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .gap(12.0)
                            .child(ctx_err_col)
                            .child(
                                kui_ui::text_el(ui, str(ctx_chars, " / 500"))
                                    .flex_none()
                                    .text_size(12.0)
                                    .line_height(16.0)
                                    .text_color(ctx_count_color)
                                    .whitespace_nowrap(),
                            ),
                    ),
            );

        // Card 4: Password (.ui-sp-card--alone) with animated pro_fold drawer
        let pw_sub = if s.draft.has_password {
            kui::tr(
                ui,
                "Password configured · sign in with password or email link",
                "已设置密码 · 可使用密码或邮件链接登录",
            )
        } else {
            kui::tr(
                ui,
                "You sign in with a link sent to your email",
                "你当前通过发送到邮箱的验证链接登录",
            )
        };
        let pw_btn_label = if s.draft.has_password {
            kui::tr(ui, "Change password", "修改密码")
        } else {
            kui::tr(ui, "Add password", "设置密码")
        };

        var password_card = kui_ui::div(ui)
            .id_u64(key(base, "password-card"))
            .role(kgpui::Role.Region)
            .aria_label(kui::tr(ui, "Password", "密码"))
            .w_full()
            .mt(24.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .child(
                card_row_container(ui, narrow, false, p)
                    .child(
                        kui_ui::div(ui)
                            .min_w_0()
                            .flex_col()
                            .child(
                                kui_ui::text_el(ui, kui::tr(ui, "Password", "密码"))
                                    .text_size(13.0)
                                    .line_height(20.0)
                                    .font_medium()
                                    .text_color(p.strong),
                            )
                            .child(
                                kui_ui::text_el(ui, pw_sub)
                                    .text_size(12.0)
                                    .line_height(16.0)
                                    .text_color(p.muted),
                            ),
                    )
                    .child(sp_btn(
                        ui,
                        key(base, "toggle-password-btn"),
                        pw_btn_label,
                        kui::ProBtnStyle.Secondary,
                        false,
                        kui::ProIcon.Upload,
                        p,
                    )),
            );

        let pw_fold_amt = kui::pro_phase(ui, key(base, "password-fold-phase"), s.password_open, 0.24, 0.18);
        if pw_fold_amt > 0.001 {
            let pw_ready = kui::utf8_char_count(s.password_draft) >= 8;
            let pw_ph = kui::tr(ui, "At least 8 characters", "至少 8 个字符");
            var pw_input_box = kui_ui::div(ui)
                .id_u64(key(base, "password-box"))
                .h(32.0)
                .pl(10.0)
                .pr(4.0)
                .rounded(7.0)
                .bg(input_surface)
                .border_1()
                .border_color(if pw_focused { p.focus } else { input_border })
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(kui::input_line(ui, s.password_ed, pw_ph, 13.0, 30.0, p.ink, p.faint, p.accent_soft))
                .child(
                    kui_ui::div(ui)
                        .id_u64(key(base, "reveal-password"))
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Toggle password visibility", "显示或隐藏密码"))
                        .tab_index(0)
                        .size(24.0)
                        .flex_none()
                        .rounded(5.0)
                        .hover_bg(p.hover)
                        .focus_ring(p.focus)
                        .cursor_pointer()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(kui::pro_icon(
                            ui,
                            kui::ProIcon.Eye,
                            14.0,
                            if s.password_revealed { p.ink } else { p.muted },
                        )),
                );
            if narrow { pw_input_box = pw_input_box.w_full(); } else { pw_input_box = pw_input_box.w(260.0).flex_none(); }

            var pw_save_wrap = kui_ui::div(ui)
                .flex_none()
                .child(sp_btn(
                    ui,
                    key(base, "save-password"),
                    kui::tr(ui, "Save password", "保存密码"),
                    kui::ProBtnStyle.Primary,
                    false,
                    kui::ProIcon.Upload,
                    p,
                ));
            if !pw_ready { pw_save_wrap = pw_save_wrap.opacity(0.45); }

            var pw_drawer = kui_ui::div(ui)
                .w_full()
                .py_pad(12.0)
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .border_t_1()
                .border_color(p.line);
            if narrow {
                pw_drawer = pw_drawer.flex_col().items_stretch().gap(10.0);
            } else {
                pw_drawer = pw_drawer.flex_row().items_center().justify_between().gap(16.0);
            }
            pw_drawer = pw_drawer
                .child(pw_input_box)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(sp_btn(
                            ui,
                            key(base, "cancel-password"),
                            kui::tr(ui, "Cancel", "取消"),
                            kui::ProBtnStyle.Secondary,
                            false,
                            kui::ProIcon.Upload,
                            p,
                        ))
                        .child(pw_save_wrap),
                );

            password_card = password_card.child(kui::pro_fold(
                ui,
                key(base, "password-fold"),
                pw_fold_amt,
                if narrow { 98.0 } else { 58.0 },
                pw_drawer,
            ));
        }

        kui_ui::div(ui)
            .w_full()
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Profile", "个人资料"))
                    .text_size(24.0)
                    .line_height(32.0)
                    .font_medium()
                    .text_color(p.strong),
            )
            .child(
                kui_ui::div(ui)
                    .mt(4.0)
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .gap(5.0)
                    .child(
                        kui_ui::text_el(
                            ui,
                            kui::tr(ui, "Manage your personal details.", "管理你的个人信息。"),
                        )
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.text),
                    )
                    .child(learn_more),
            )
            .child(note_banner)
            .child(profile_card)
            .child(time_section)
            .child(personal_ctx_section)
            .child(password_card)
    };

    var page = kui_ui::div(ui)
        .id_u64(page_root_eid)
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
                        .pt(pad_top)
                        .pb(scroll_pb)
                        .px_pad(pad_x)
                        .flex_col()
                        .items_center()
                        .child(
                            kui::pro_view_transition(
                                ui,
                                key(base, "page-body-vtx"),
                                if s.loading { 1 } else { 2 },
                                body,
                            )
                            .w_full()
                            .max_w(760.0)
                            .flex_none(),
                        ),
                ),
        );

    // Floating Unsaved Changes Bar (animated pro_phase presence; non-interactive while fading out)
    let dirty_amt = kui::pro_phase(ui, key(base, "dirty-bar-pres"), dirty, 0.22, 0.18);
    if dirty_amt > 0.005 {
        let can_save = s.draft.is_valid();
        let discard_id: u64 = if dirty { key(base, "discard-btn") } else { 0 };
        let save_id: u64 = if dirty { key(base, "save-btn") } else { 0 };
        var save_wrap = kui_ui::div(ui)
            .flex_none()
            .child(sp_btn(
                ui,
                save_id,
                kui::tr(ui, "Save changes", "保存更改"),
                kui::ProBtnStyle.Primary,
                false,
                kui::ProIcon.Upload,
                p,
            ));
        if !can_save { save_wrap = save_wrap.opacity(0.45); }

        let bar_w = ui.bounds_of(key(base, "dirty-bar")).size.width;
        let est_w: f32 = if bar_w > 1.0 { bar_w } else { 292.0 };
        let bar_left = max(16.0, (page_w - est_w) * 0.5);
        var dirty_inner = kui_ui::div(ui)
            .absolute()
            .bottom(16.0 - 10.0 * (1.0 - dirty_amt))
            .left(bar_left)
            .opacity(dirty_amt)
            .h(42.0)
            .pl(14.0)
            .pr(8.0)
            .rounded(11.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line_strong)
            .shadow_lg()
            .flex_row()
            .items_center()
            .gap(12.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Unsaved changes", "有未保存的更改"))
                    .text_size(12.5)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap(),
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(sp_btn(
                        ui,
                        discard_id,
                        kui::tr(ui, "Discard", "放弃"),
                        kui::ProBtnStyle.Ghost,
                        false,
                        kui::ProIcon.Upload,
                        p,
                    ))
                    .child(save_wrap),
            );
        if dirty {
            dirty_inner = dirty_inner
                .id_u64(key(base, "dirty-bar"))
                .role(kgpui::Role.Region)
                .aria_label(kui::tr(ui, "Unsaved changes", "未保存更改"));
        }

        page = page.child(dirty_inner);
    }

    // Anchored Floating Combobox Popover (scrim BEFORE popover so popover sits above scrim)
    let menu_open = !s.loading && s.open_menu != OpenMenu.None;
    let pop_amt = kui::pro_phase(ui, key(base, "select-popover-pres"), menu_open, 0.18, 0.14);
    let shown_menu = if menu_open { s.open_menu } else { s.last_menu };
    if !s.loading && shown_menu != OpenMenu.None && (menu_open || pop_amt > 0.005) {
        if menu_open {
            page = page.child(
                kui_ui::div(ui)
                    .id_u64(key(base, "select-scrim"))
                    .absolute()
                    .overlay()
                    .z_index(20)
                    .inset_0(),
            );
        }
        page = page.child(render_open_dropdown(s, ui, base, shown_menu, menu_open, pop_amt, p));
    }

    // Bottom-right Auto-Dismiss Toast (2.6s + hover pause)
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

fn render(s: SettingsProfileScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(s.id_str);
    let shell_base = key(base, "shell");

    s.update(ui, base);

    if s.standalone {
        return s.render_page(ui, base, ui.viewport_w);
    }

    let side_w = s.shell.page_sidebar_width(ui, shell_base);
    let inset: f32 = if side_w == 0.0 { 16.0 } else { 8.0 };
    let fallback_w = max(1.0, ui.viewport_w - side_w - inset);
    let page = s.render_page(ui, base, fallback_w);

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
    let saved_full = s.saved.full_name();
    let saved_email: const u8[:] = if s.saved.email.len > 0 { s.saved.email } else { "alex@acme.com" };

    let root = s.shell.app_shell_page(
        ui,
        page,
        true,
        shell_base,
        ws_str,
        saved_full,
        saved_email,
        items,
        groups,
    );

    if s.shell.last_event == kui::AppShellEvent.Navigate {
        s.emit(SettingsProfileEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    } else if s.shell.last_event == kui::AppShellEvent.Back {
        s.emit(SettingsProfileEvent.Navigate { label: buf64("Back to app") });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: SettingsProfileScreen[16] = [SettingsProfileScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("settings-profile:preview") {
        s = new("settings-profile");
    }
    s.render(ui)
}
