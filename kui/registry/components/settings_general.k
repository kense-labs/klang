// SettingsGeneral — Workspace general settings with icon upload, URL slug, expandable 2,000-char
// company context editor, dirty-state save/discard bar, loading skeleton, and name-verified
// workspace deletion guard inside AppShell (Settings preset) or standalone mode.
// 1:1 source-level pure-K port of KUI registry/src/components/settings_general.rs.

namespace kui_settings_general;

import std;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

const MAX_CONTEXT_CHARS: i64 = 2000;

const EXPAND_SVG: const u8[:] = "<path d=\"M16.5 3h4.5v4.5M21 3l-6 6M7.5 21H3v-4.5M3 21l6-6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.7\"/>";
const COLLAPSE_SVG: const u8[:] = "<path d=\"M15 9h6M15 9V3M15 9l6-6M9 15H3M9 15v6M9 15l-6 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.7\"/>";

const ICON_PRESETS: (const u8[:])[4] = ["indigo", "emerald", "amber", "violet"];

// --- Fixed-Buffer & Unicode Helpers ---

fn key(base: u64, suffix: const u8[:]) -> u64 {
    kui_ui::eid_child(base, suffix)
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

fn buf4096(s: const u8[:]) -> u8[..4096] {
    var out: u8[..4096] = [];
    var n = min(s.len, 4096);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { out.append(s[0..n]); }
    out
}

fn is_ws_codepoint(cp: u32) -> bool {
    cp == ' ' || cp == '\t' || cp == '\n' || cp == '\r'
        || cp == 0x0B || cp == 0x0C || cp == 0x00A0
        || cp == 0x1680 || (cp >= 0x2000 && cp <= 0x200A)
        || cp == 0x2028 || cp == 0x2029 || cp == 0x202F
        || cp == 0x205F || cp == 0x3000
}

fn trim_slice(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    while lo < s.len {
        let cp, nxt = kui_ui::utf8_next(s, lo);
        if !is_ws_codepoint(cp) { break; }
        if nxt <= lo { lo += 1; } else { lo = nxt; }
    }
    var hi: i64 = s.len;
    while hi > lo {
        var prev = hi - 1;
        while prev > lo && (s[prev] & 0xc0) == 0x80 { prev -= 1; }
        let cp, _ = kui_ui::utf8_next(s, prev);
        if !is_ws_codepoint(cp) { break; }
        hi = prev;
    }
    s[lo..hi]
}

fn format_char_count(n: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if n < 1000 {
        let s = str(n);
        let k = min(s.len, 16);
        if k > 0 { out.append(s[0..k]); }
        return out;
    }
    let hi = n / 1000;
    let lo = n % 1000;
    let s = if lo < 10 {
        str(hi, ",00", lo)
    } else if lo < 100 {
        str(hi, ",0", lo)
    } else {
        str(hi, ",", lo)
    };
    let k = min(s.len, 16);
    if k > 0 { out.append(s[0..k]); }
    out
}

// Extract the first non-whitespace Unicode scalar from `name` and uppercase it
// (supports ASCII, Latin-1 lowercase accents, and preserves CJK / Unicode characters).
fn first_upper_initial(name: const u8[:]) -> u8[..8] {
    var out: u8[..8] = [];
    let trimmed = trim_slice(name);
    if trimmed.len == 0 {
        out.push('A');
        return out;
    }
    let cp, nxt = kui_ui::utf8_next(trimmed, 0);
    if cp >= 'a' && cp <= 'z' {
        out.push((cp - 32) as u8);
        return out;
    }
    if (cp >= 0xE0 && cp <= 0xF6) || (cp >= 0xF8 && cp <= 0xFE) {
        let up = cp - 32;
        out.push((0xC0 | (up >> 6)) as u8);
        out.push((0x80 | (up & 0x3F)) as u8);
        return out;
    }
    let n = min(nxt, 8);
    if n > 0 {
        out.append(trimmed[0..n]);
    } else {
        out.push('A');
    }
    out
}

// --- Public Data Model & Events (1:1 Rust Parity) ---

// Editable workspace configuration values managed by SettingsGeneralScreen.
struct WorkspaceValues {
    name: u8[..256] = [],
    slug: u8[..256] = [],
    context: u8[..4096] = [],
    has_icon: bool = false,
    icon: u8[..64] = [],
}

fn workspace_default() -> WorkspaceValues {
    WorkspaceValues {
        name: buf256("Acme"),
        slug: buf256("acme"),
        context: [],
        has_icon: false,
        icon: [],
    }
}

fn workspace_new(name: const u8[:], slug: const u8[:]) -> WorkspaceValues {
    WorkspaceValues {
        name: buf256(name),
        slug: buf256(slug),
        context: [],
        has_icon: false,
        icon: [],
    }
}

fn with_context(w: WorkspaceValues, context: const u8[:]) -> WorkspaceValues {
    var out = w;
    out.context = buf4096(context);
    out
}

fn with_icon(w: WorkspaceValues, icon: const u8[:], present: bool = true) -> WorkspaceValues {
    var out = w;
    if present && icon.len > 0 {
        out.has_icon = true;
        out.icon = buf64(icon);
    } else {
        out.has_icon = false;
        out.icon.resize(0);
    }
    out
}

// Normalize a raw string into a lowercase URL-safe workspace slug (1:1 with WorkspaceValues::sanitize_slug).
fn sanitize_slug(raw: const u8[:]) -> u8[..256] {
    let trimmed = trim_slice(raw);
    var out: u8[..256] = [];
    var prev_dash = false;
    var off: i64 = 0;
    while off < trimmed.len {
        let cp, nxt = kui_ui::utf8_next(trimmed, off);
        if nxt <= off { off += 1; } else { off = nxt; }
        if (cp >= 'a' && cp <= 'z') || (cp >= '0' && cp <= '9') {
            if out.len < 256 { out.push(cp as u8); }
            prev_dash = false;
        } else if cp >= 'A' && cp <= 'Z' {
            if out.len < 256 { out.push((cp + 32) as u8); }
            prev_dash = false;
        } else if (cp == '-' || cp == '_' || is_ws_codepoint(cp)) && out.len > 0 && !prev_dash {
            if out.len < 256 { out.push('-'); }
            prev_dash = true;
        }
    }
    while out.len > 0 && out[out.len - 1] == '-' {
        out.resize(out.len - 1);
    }
    out
}

fn is_valid(w: const WorkspaceValues&) -> bool {
    let clean_slug = sanitize_slug(w.slug);
    trim_slice(w.name).len > 0
        && clean_slug.len > 0
        && kui::utf8_char_count(w.context) <= MAX_CONTEXT_CHARS
}

fn values_equal(a: const WorkspaceValues&, b: const WorkspaceValues&) -> bool {
    a.name == b.name
        && a.slug == b.slug
        && a.context == b.context
        && a.has_icon == b.has_icon
        && (!a.has_icon || a.icon == b.icon)
}

// Account identity displayed at the bottom of the settings sidebar.
struct SettingsGeneralUser {
    name: u8[..128] = [],
    email: u8[..128] = [],
}

fn user_default() -> SettingsGeneralUser {
    SettingsGeneralUser {
        name: buf128("Alex Morgan"),
        email: buf128("alex@acme.com"),
    }
}

fn user_new(name: const u8[:], email: const u8[:]) -> SettingsGeneralUser {
    SettingsGeneralUser {
        name: buf128(name),
        email: buf128(email),
    }
}

// Events emitted by SettingsGeneralScreen.
enum SettingsGeneralEvent {
    Save { workspace: WorkspaceValues },
    Delete,
    Navigate { label: u8[..64] },
}

// Workspace general settings screen (`settings-general`).
struct SettingsGeneralScreen {
    id_str: const u8[:] = "settings-general",
    shell: kui::AppShell = kui::AppShell {
        id_str: "settings-general-shell",
        preset: kui::AppShellPreset.Settings,
        active_nav: 4,
        back_label: "Settings",
        side_cards: false,
        has_work_area: false,
        panel_open: false,
        ..
    },
    standalone: bool = false,
    loading: bool = false,
    saved: WorkspaceValues = WorkspaceValues {},
    draft: WorkspaceValues = WorkspaceValues {},
    user: SettingsGeneralUser = SettingsGeneralUser {},
    icon_cycle: i64 = 0,
    context_expanded: bool = false,
    delete_open: bool = false,
    delete_confirm_text: u8[..256] = [],
    name_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    slug_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    context_ed: kui::LongEditor = kui::LongEditor { id: 0, mode: kui::InputMode.Multi, .. },
    delete_ed: kui::Editor = kui::Editor { id: 0, mode: kui::InputMode.Single, .. },
    toast_kind: i64 = 0, // 0=none, 1=saved, 2=icon_updated, 3=icon_removed, 4=deleted
    toast_timer: kui::ProToastTimer = kui::ProToastTimer {},
    started_at: f64 = -1.0,
    page_width: f32 = 720.0,
    last_vp_w: f32 = 0.0,
    events: SettingsGeneralEvent[..8] = [],
}

fn init_editors(s: SettingsGeneralScreen&, base: u64) {
    s.name_ed = kui::Editor { id: key(base, "name-editor"), mode: kui::InputMode.Single, .. };
    s.slug_ed = kui::Editor { id: key(base, "slug-editor"), mode: kui::InputMode.Single, .. };
    s.context_ed = kui::LongEditor { id: key(base, "context-editor"), mode: kui::InputMode.Multi, .. };
    s.delete_ed = kui::Editor { id: key(base, "delete-editor"), mode: kui::InputMode.Single, .. };
    kui::set_text(s.name_ed, s.draft.name);
    kui::set_text(s.slug_ed, s.draft.slug);
    kui::long_set_text(s.context_ed, s.draft.context);
    kui::set_text(s.delete_ed, s.delete_confirm_text);
}

fn init_screen(s: SettingsGeneralScreen&, id: const u8[:]) {
    let base = kui_ui::eid_hash(id);
    let init_ws = workspace_default();
    s.id_str = id;
    s.shell = kui::app_shell_with_active(
        kui::app_shell_with_preset(
            kui::app_shell_new("settings-general-shell", kui::AppShellLayout.Inset),
            kui::AppShellPreset.Settings,
        ),
        4,
    );
    s.standalone = false;
    s.loading = false;
    s.saved = init_ws;
    s.draft = init_ws;
    s.user = user_default();
    s.icon_cycle = 0;
    s.context_expanded = false;
    s.delete_open = false;
    s.delete_confirm_text.resize(0);
    s.toast_kind = 0;
    s.toast_timer = kui::ProToastTimer {};
    s.started_at = -1.0;
    s.page_width = 720.0;
    s.last_vp_w = 0.0;
    s.events.resize(0);
    init_editors(s, base);
}

fn new(id: const u8[:] = "settings-general") -> SettingsGeneralScreen {
    var s = SettingsGeneralScreen {};
    init_screen(s, id);
    s
}

// --- Builders ---

fn with_workspace(s: SettingsGeneralScreen, ws: WorkspaceValues) -> SettingsGeneralScreen {
    var out = s;
    out.saved = ws;
    out.draft = ws;
    kui::set_text(out.name_ed, out.draft.name);
    kui::set_text(out.slug_ed, out.draft.slug);
    kui::long_set_text(out.context_ed, out.draft.context);
    out
}

fn with_user(s: SettingsGeneralScreen, u: SettingsGeneralUser) -> SettingsGeneralScreen {
    var out = s;
    out.user = u;
    out
}

fn with_loading(s: SettingsGeneralScreen, loading: bool) -> SettingsGeneralScreen {
    var out = s;
    out.loading = loading;
    out
}

fn with_standalone(s: SettingsGeneralScreen, standalone: bool) -> SettingsGeneralScreen {
    var out = s;
    out.standalone = standalone;
    out
}

// --- Queries & Runtime Mutators (1:1 Rust Parity) ---

fn workspace(s: const SettingsGeneralScreen&) -> const WorkspaceValues& {
    s.saved
}

fn user(s: const SettingsGeneralScreen&) -> const SettingsGeneralUser& {
    s.user
}

fn draft(s: const SettingsGeneralScreen&) -> const WorkspaceValues& {
    s.draft
}

fn is_dirty(s: const SettingsGeneralScreen&) -> bool {
    !values_equal(s.draft, s.saved)
}

fn is_loading(s: const SettingsGeneralScreen&) -> bool {
    s.loading
}

fn set_loading(s: SettingsGeneralScreen&, loading: bool) {
    s.loading = loading;
}

fn is_delete_open(s: const SettingsGeneralScreen&) -> bool {
    s.delete_open
}

fn can_confirm_delete(s: const SettingsGeneralScreen&) -> bool {
    trim_slice(s.saved.name).len > 0 && trim_slice(s.delete_confirm_text) == s.saved.name
}

fn emit(s: SettingsGeneralScreen&, ev: SettingsGeneralEvent) {
    if s.events.len >= 8 {
        for i in 1..s.events.len {
            s.events[i - 1] = s.events[i];
        }
        s.events[s.events.len - 1] = ev;
        return;
    }
    s.events.push(ev);
}

fn events(s: const SettingsGeneralScreen&) -> const SettingsGeneralEvent[:] {
    s.events
}

fn clear_events(s: SettingsGeneralScreen&) {
    s.events.resize(0);
}

fn show_toast_kind(s: SettingsGeneralScreen&, kind: i64) {
    s.toast_kind = kind;
    s.toast_timer = kui::ProToastTimer {
        started: kui_ui::now_secs(),
        paused: 0.0,
        hover_start: -1.0,
    };
}

fn open_delete_confirm(s: SettingsGeneralScreen&) {
    s.delete_open = true;
    s.delete_confirm_text.resize(0);
    kui::set_text(s.delete_ed, "");
}

fn cancel_delete_confirm(s: SettingsGeneralScreen&) {
    s.delete_open = false;
    s.delete_confirm_text.resize(0);
    kui::set_text(s.delete_ed, "");
}

fn set_delete_confirmation(s: SettingsGeneralScreen&, input: const u8[:]) {
    s.delete_confirm_text = buf256(input);
    kui::set_text(s.delete_ed, s.delete_confirm_text);
}

fn confirm_delete(s: SettingsGeneralScreen&) -> bool {
    if !s.can_confirm_delete() { return false; }
    s.delete_open = false;
    s.delete_confirm_text.resize(0);
    kui::set_text(s.delete_ed, "");
    s.show_toast_kind(4);
    s.emit(SettingsGeneralEvent.Delete);
    true
}

fn upload_icon(s: SettingsGeneralScreen&, icon_key: const u8[:]) {
    let present = icon_key.len > 0;
    s.draft.has_icon = present;
    s.draft.icon = buf64(icon_key);
    s.saved.has_icon = present;
    s.saved.icon = buf64(icon_key);
    s.show_toast_kind(2);
    s.emit(SettingsGeneralEvent.Save { workspace: s.saved });
}

fn remove_icon(s: SettingsGeneralScreen&) {
    if s.draft.has_icon || s.saved.has_icon {
        s.draft.has_icon = false;
        s.draft.icon.resize(0);
        s.saved.has_icon = false;
        s.saved.icon.resize(0);
        s.show_toast_kind(3);
        s.emit(SettingsGeneralEvent.Save { workspace: s.saved });
    }
}

fn toggle_context_expanded(s: SettingsGeneralScreen&) {
    s.context_expanded = !s.context_expanded;
}

fn set_draft_fields(s: SettingsGeneralScreen&, name: const u8[:], slug: const u8[:], context: const u8[:]) {
    s.draft.name = buf256(name);
    s.draft.slug = buf256(slug);
    s.draft.context = buf4096(context);
    kui::set_text(s.name_ed, s.draft.name);
    kui::set_text(s.slug_ed, s.draft.slug);
    kui::long_set_text(s.context_ed, s.draft.context);
}

fn commit_save(s: SettingsGeneralScreen&) -> bool {
    let clean_slug = sanitize_slug(s.draft.slug);
    let trimmed_name = buf256(trim_slice(s.draft.name));
    if trimmed_name.len == 0
        || clean_slug.len == 0
        || kui::utf8_char_count(s.draft.context) > MAX_CONTEXT_CHARS
    {
        return false;
    }
    s.draft.name = trimmed_name;
    s.draft.slug = clean_slug;
    if values_equal(s.draft, s.saved) {
        kui::set_text(s.name_ed, s.draft.name);
        kui::set_text(s.slug_ed, s.draft.slug);
        return false;
    }
    s.saved = s.draft;
    kui::set_text(s.name_ed, s.saved.name);
    kui::set_text(s.slug_ed, s.saved.slug);
    kui::long_set_text(s.context_ed, s.saved.context);
    s.show_toast_kind(1);
    s.emit(SettingsGeneralEvent.Save { workspace: s.saved });
    true
}

fn discard_changes(s: SettingsGeneralScreen&) {
    s.draft = s.saved;
    kui::set_text(s.name_ed, s.saved.name);
    kui::set_text(s.slug_ed, s.saved.slug);
    kui::long_set_text(s.context_ed, s.saved.context);
}

// --- Internal Helpers ---

fn ensure_editors(s: SettingsGeneralScreen&, base: u64) {
    let name_eid = key(base, "name-editor");
    if s.name_ed.id != name_eid {
        init_editors(s, base);
    }
}

fn toast_message(ui: const kui_ui::Ui&, kind: i64) -> const u8[:] {
    if kind == 1 { return kui::tr(ui, "Changes saved", "更改已保存"); }
    if kind == 2 { return kui::tr(ui, "Workspace icon updated", "工作区图标已更新"); }
    if kind == 3 { return kui::tr(ui, "Workspace icon removed", "已移除工作区图标"); }
    if kind == 4 { return kui::tr(ui, "Workspace scheduled for deletion", "已确认删除工作区"); }
    ""
}

fn sg_btn(
    ui: kui_ui::Ui&,
    eid: u64,
    label: const u8[:],
    has_icon: bool,
    icon: kui::ProIcon,
    style_kind: kui::ProBtnStyle,
    small: bool,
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
        .aria_label(label)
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
    if bc.a > 0.001 {
        btn = btn.border_1().border_color(bc);
    }
    if has_icon {
        btn = btn.child(kui::pro_icon(ui, icon, isz, fg_c));
    }
    btn.child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap())
}

// --- Frame Input Processing ---

fn update(s: SettingsGeneralScreen&, ui: kui_ui::Ui&, base: u64) {
    s.ensure_editors(base);
    if s.started_at < 0.0 {
        s.started_at = kui_ui::now_secs();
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

    // Clicking outer input box padding / URL prefix focuses the embedded editor
    if ui.was_clicked(key(base, "name-box")) {
        ui.set_focus(s.name_ed.id, false);
    }
    if ui.was_clicked(key(base, "slug-box")) {
        ui.set_focus(s.slug_ed.id, false);
    }
    if ui.was_clicked(key(base, "ctx-box")) {
        ui.set_focus(s.context_ed.id, false);
    }
    if s.delete_open && ui.was_clicked(key(base, "del-box")) {
        ui.set_focus(s.delete_ed.id, false);
    }

    // Persistent editor input handling (preserves cursor, selection, Mid-string edits, Cmd/Ctrl+A/C/X/V)
    let name_ev = kui::edit_input(s.name_ed, ui);
    if name_ev == kui::EditEvent.Changed {
        s.draft.name = s.name_ed.value;
    } else if name_ev == kui::EditEvent.Submitted {
        s.draft.name = s.name_ed.value;
        let _ = s.commit_save();
    }

    let slug_ev = kui::edit_input(s.slug_ed, ui);
    if slug_ev == kui::EditEvent.Changed {
        s.draft.slug = s.slug_ed.value;
    } else if slug_ev == kui::EditEvent.Submitted {
        s.draft.slug = s.slug_ed.value;
        let _ = s.commit_save();
    }

    let ctx_ev = kui::long_edit_input(s.context_ed, ui, true);
    if ctx_ev == kui::EditEvent.Changed {
        s.draft.context = s.context_ed.value;
    } else if ctx_ev == kui::EditEvent.Submitted {
        s.draft.context = s.context_ed.value;
        let _ = s.commit_save();
    }

    if s.delete_open {
        let del_ev = kui::edit_input(s.delete_ed, ui);
        if del_ev == kui::EditEvent.Changed {
            s.delete_confirm_text = s.delete_ed.value;
        } else if del_ev == kui::EditEvent.Submitted {
            s.delete_confirm_text = s.delete_ed.value;
            if s.confirm_delete() && ui.is_focused(s.delete_ed.id) {
                ui.clear_focus();
            }
        } else if del_ev == kui::EditEvent.Cancelled {
            s.cancel_delete_confirm();
            if ui.is_focused(s.delete_ed.id) {
                ui.clear_focus();
            }
        }
    }

    // Button clicks
    if ui.was_clicked(key(base, "upload-icon")) {
        let preset = ICON_PRESETS[s.icon_cycle % 4];
        s.icon_cycle += 1;
        s.upload_icon(preset);
    }
    if ui.was_clicked(key(base, "remove-icon")) {
        s.remove_icon();
    }
    if ui.was_clicked(key(base, "expand-context")) {
        s.toggle_context_expanded();
    }
    if ui.was_clicked(key(base, "delete-trigger")) {
        if s.delete_open {
            s.cancel_delete_confirm();
        } else {
            s.open_delete_confirm();
        }
    }
    if ui.was_clicked(key(base, "cancel-delete-btn")) {
        s.cancel_delete_confirm();
        if ui.is_focused(s.delete_ed.id) {
            ui.clear_focus();
        }
    }
    if ui.was_clicked(key(base, "confirm-delete-btn")) {
        if s.confirm_delete() && ui.is_focused(s.delete_ed.id) {
            ui.clear_focus();
        }
    }
    if ui.was_clicked(key(base, "discard-btn")) {
        s.discard_changes();
    }
    if ui.was_clicked(key(base, "save-btn")) {
        let _ = s.commit_save();
    }

    // Screen-level keyboard shortcuts: Cmd/Ctrl+S saves dirty valid changes; Escape closes delete drawer
    if !shell_overlay_open {
        var cmd_s = false;
        var esc = false;
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                if (ev.meta || ev.ctrl) && (k == "s" || k == "S") {
                    cmd_s = true;
                } else if k == "Escape" {
                    esc = true;
                }
            }
        }
        if cmd_s {
            let _ = s.commit_save();
        } else if esc && s.delete_open {
            s.cancel_delete_confirm();
            if ui.is_focused(s.delete_ed.id) {
                ui.clear_focus();
            }
        }
    }
}

// --- Sub-View Renderers ---

fn render_workspace_icon(s: const SettingsGeneralScreen&, ui: kui_ui::Ui&, base: u64, p: kui::ProPalette) -> kui_ui::El {
    let initial = first_upper_initial(s.draft.name);

    var tile_bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };
    var tile_fg = p.ink;
    var tile_border = p.line_strong;
    if s.draft.has_icon {
        if s.draft.icon == "indigo" {
            tile_bg = p.blue.opacity(if p.dark { 0.24 } else { 0.14 });
            tile_fg = p.blue;
            tile_border = p.blue.opacity(0.36);
        } else if s.draft.icon == "emerald" {
            tile_bg = p.green.opacity(if p.dark { 0.22 } else { 0.15 });
            tile_fg = p.green_ink;
            tile_border = p.green.opacity(0.36);
        } else if s.draft.icon == "amber" {
            tile_bg = p.amber.opacity(if p.dark { 0.22 } else { 0.16 });
            tile_fg = p.amber_ink;
            tile_border = p.amber.opacity(0.36);
        } else {
            tile_bg = p.purple.opacity(if p.dark { 0.24 } else { 0.14 });
            tile_fg = p.purple;
            tile_border = p.purple.opacity(0.36);
        }
    }

    var wrap = kui_ui::div(ui)
        .id_u64(key(base, "workspace-icon-tile"))
        .relative()
        .size(36.0)
        .flex_none()
        .rounded(10.0)
        .bg(tile_bg)
        .border_1()
        .border_color(tile_border)
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, initial).text_size(14.0).font_medium().text_color(tile_fg));

    if s.draft.has_icon {
        let remove_eid = key(base, "remove-icon");
        let rm_border = if ui.is_hovered(remove_eid) { p.ink } else { p.line_strong };
        wrap = wrap.child(
            kui_ui::div(ui)
                .id_u64(remove_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Remove workspace icon", "移除工作区图标"))
                .tab_index(0)
                .absolute()
                .top(-4.0)
                .right(-4.0)
                .size(18.0)
                .rounded_full()
                .bg(p.card)
                .border_1()
                .border_color(rm_border)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.muted))
        );
    }
    wrap
}

fn render_loading_skeleton(ui: kui_ui::Ui&, base: u64, narrow: bool, page_w: f32, phase: f32, p: kui::ProPalette) -> kui_ui::El {
    let field_w: f32 = if narrow { 220.0 } else { 260.0 };
    let wide_sub: f32 = min(360.0, max(160.0, page_w - 48.0));
    let danger_sub_w: f32 = min(240.0, max(140.0, page_w - 64.0));

    var r1 = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(if narrow { 12.0 } else { 10.0 })
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .child(
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 104.0, 12.0, 4.0, phase))
                .child(kui::pro_skeleton_bar_shimmer(ui, 172.0, 10.0, 4.0, phase + 0.08))
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 36.0, 36.0, 10.0, phase + 0.12))
                .child(kui::pro_skeleton_bar_shimmer(ui, 72.0, 28.0, 6.0, phase + 0.16))
        );
    r1 = if narrow {
        r1.flex_col().items_stretch().gap(10.0)
    } else {
        r1.flex_row().items_center().justify_between().gap(24.0)
    };

    var r2_input = kui::pro_skeleton_bar_shimmer(ui, field_w, 32.0, 7.0, phase + 0.28);
    if narrow { r2_input = r2_input.w_full(); }
    var r2 = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(if narrow { 12.0 } else { 10.0 })
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .border_t_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 112.0, 12.0, 4.0, phase + 0.20))
                .child(kui::pro_skeleton_bar_shimmer(ui, 168.0, 10.0, 4.0, phase + 0.24))
        )
        .child(r2_input);
    r2 = if narrow {
        r2.flex_col().items_stretch().gap(10.0)
    } else {
        r2.flex_row().items_center().justify_between().gap(24.0)
    };

    var r3_input = kui::pro_skeleton_bar_shimmer(ui, field_w, 32.0, 7.0, phase + 0.40);
    if narrow { r3_input = r3_input.w_full(); }
    var r3 = kui_ui::div(ui)
        .min_h(60.0)
        .py_pad(if narrow { 12.0 } else { 10.0 })
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .border_t_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 102.0, 12.0, 4.0, phase + 0.32))
                .child(kui::pro_skeleton_bar_shimmer(ui, 196.0, 10.0, 4.0, phase + 0.36))
        )
        .child(r3_input);
    r3 = if narrow {
        r3.flex_col().items_stretch().gap(10.0)
    } else {
        r3.flex_row().items_center().justify_between().gap(24.0)
    };

    var danger_skel = kui_ui::div(ui)
        .w_full()
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .min_h(60.0)
        .py_pad(if narrow { 12.0 } else { 10.0 })
        .pl(if narrow { 14.0 } else { 16.0 })
        .pr(if narrow { 14.0 } else { 12.0 })
        .child(
            kui_ui::div(ui).flex_col().gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 116.0, 12.0, 4.0, phase + 0.60))
                .child(kui::pro_skeleton_bar_shimmer(ui, danger_sub_w, 10.0, 4.0, phase + 0.64))
        )
        .child(kui::pro_skeleton_bar_shimmer(ui, 134.0, 30.0, 8.0, phase + 0.68));
    danger_skel = if narrow {
        danger_skel.flex_col().items_start().gap(10.0)
    } else {
        danger_skel.flex_row().items_center().justify_between().gap(24.0)
    };

    kui_ui::div(ui)
        .id_u64(key(base, "loading-skeleton"))
        .w_full()
        .max_w(760.0)
        .flex_col()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "General", "常规"))
                .text_size(24.0)
                .line_height(32.0)
                .font_medium()
                .text_color(p.strong)
        )
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Set up the basics of your workspace.", "设置工作区的基础信息。"))
                .mt(4.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.text)
        )
        .child(
            kui_ui::div(ui)
                .mt(24.0)
                .w_full()
                .rounded(12.0)
                .bg(p.card)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .child(r1)
                .child(r2)
                .child(r3)
        )
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .gap(6.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 124.0, 14.0, 4.0, phase + 0.44))
                .child(kui::pro_skeleton_bar_shimmer(ui, wide_sub, 12.0, 4.0, phase + 0.48))
        )
        .child(
            kui_ui::div(ui)
                .mt(12.0)
                .w_full()
                .child(kui::pro_skeleton_bar_shimmer(ui, 760.0, 84.0, 8.0, phase + 0.52).w_full())
        )
        .child(
            kui_ui::div(ui)
                .mt(36.0)
                .flex_col()
                .gap(12.0)
                .child(kui::pro_skeleton_bar_shimmer(ui, 92.0, 14.0, 4.0, phase + 0.56))
                .child(danger_skel)
        )
}

fn render_page(s: SettingsGeneralScreen&, ui: kui_ui::Ui&, base: u64, page_w: f32) -> kui_ui::El {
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

    let ctx_box_h = kui::pro_spring_f32(
        ui,
        key(base, "ctx-box-h"),
        if s.context_expanded { 184.0 } else { 84.0 },
        0.24,
    );
    let dirty = !s.loading && s.is_dirty();
    let scroll_pb = kui::pro_spring_f32(
        ui,
        key(base, "scroll-pb"),
        if dirty { 88.0 } else { 56.0 },
        0.22,
    );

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
    let hover_border = p.line_strong;

    let body = if s.loading {
        render_loading_skeleton(ui, base, narrow, page_w, phase, p)
    } else {
        let name_box_eid = key(base, "name-box");
        let slug_box_eid = key(base, "slug-box");
        let ctx_box_eid = key(base, "ctx-box");
        let del_box_eid = key(base, "del-box");

        let name_focused = ui.is_focused(s.name_ed.id);
        let slug_focused = ui.is_focused(s.slug_ed.id);
        let ctx_focused = ui.is_focused(s.context_ed.id);
        let del_focused = ui.is_focused(s.delete_ed.id);

        let name_hovered = ui.is_hovered(name_box_eid) || ui.is_hovered(s.name_ed.id);
        let slug_hovered = ui.is_hovered(slug_box_eid) || ui.is_hovered(s.slug_ed.id);
        let ctx_hovered = ui.is_hovered(ctx_box_eid) || ui.is_hovered(s.context_ed.id);

        let name_invalid = trim_slice(s.draft.name).len == 0;
        let slug_invalid = sanitize_slug(s.draft.slug).len == 0;
        let ctx_chars = kui::utf8_char_count(s.draft.context);
        let ctx_over = ctx_chars > MAX_CONTEXT_CHARS;

        // Row 1: Workspace icon
        var row_icon = kui_ui::div(ui)
            .id_u64(key(base, "row-icon"))
            .min_h(60.0)
            .py_pad(if narrow { 12.0 } else { 10.0 })
            .pl(if narrow { 14.0 } else { 16.0 })
            .pr(if narrow { 14.0 } else { 12.0 })
            .child(
                kui_ui::div(ui)
                    .min_w_0()
                    .flex_col()
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Workspace icon", "工作区图标"))
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong)
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Square, PNG or JPEG, up to 512 KB", "正方形 PNG 或 JPEG，最大 512 KB"))
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted)
                    )
            )
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(render_workspace_icon(s, ui, base, p))
                    .child(sg_btn(
                        ui,
                        key(base, "upload-icon"),
                        kui::tr(ui, "Upload", "上传"),
                        true,
                        kui::ProIcon.Upload,
                        kui::ProBtnStyle.Secondary,
                        true,
                    ))
            );
        row_icon = if narrow {
            row_icon.flex_col().items_stretch().gap(10.0)
        } else {
            row_icon.flex_row().items_center().justify_between().gap(24.0)
        };

        // Row 2: Workspace name
        let name_box_border = if name_invalid {
            p.red.opacity(0.65)
        } else if name_focused {
            p.focus
        } else if name_hovered {
            hover_border
        } else {
            input_border
        };
        var name_box = kui_ui::div(ui)
            .id_u64(name_box_eid)
            .h(32.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(input_surface)
            .border_1()
            .border_color(name_box_border)
            .flex_row()
            .items_center()
            .child(kui::input_line(
                ui,
                s.name_ed,
                "Acme",
                13.0,
                30.0,
                p.ink,
                p.muted,
                p.accent_soft,
            ));
        name_box = if narrow { name_box.w_full() } else { name_box.w(260.0).flex_none() };

        var row_name = kui_ui::div(ui)
            .id_u64(key(base, "row-name"))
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
                        kui_ui::text_el(ui, kui::tr(ui, "Workspace name", "工作区名称"))
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong)
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Shown in the sidebar and in invites", "显示在侧边栏与邀请链接中"))
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted)
                    )
            )
            .child(name_box);
        row_name = if narrow {
            row_name.flex_col().items_stretch().gap(10.0)
        } else {
            row_name.flex_row().items_center().justify_between().gap(24.0)
        };

        // Row 3: Workspace URL
        let slug_box_border = if slug_invalid {
            p.red.opacity(0.65)
        } else if slug_focused {
            p.focus
        } else if slug_hovered {
            hover_border
        } else {
            input_border
        };
        var slug_box = kui_ui::div(ui)
            .id_u64(slug_box_eid)
            .h(32.0)
            .px_pad(10.0)
            .rounded(7.0)
            .bg(input_surface)
            .border_1()
            .border_color(slug_box_border)
            .flex_row()
            .items_center()
            .gap(0.0)
            .child(
                kui_ui::text_el(ui, "app.workspace.ai/")
                    .flex_none()
                    .text_size(13.0)
                    .text_color(p.muted)
                    .whitespace_nowrap()
            )
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(48.0)
                    .h_full()
                    .flex_row()
                    .items_center()
                    .child(kui::input_line(
                        ui,
                        s.slug_ed,
                        "acme",
                        13.0,
                        30.0,
                        p.ink,
                        p.muted,
                        p.accent_soft,
                    ))
            );
        slug_box = if narrow { slug_box.w_full() } else { slug_box.w(260.0).flex_none() };

        var row_slug = kui_ui::div(ui)
            .id_u64(key(base, "row-slug"))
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
                        kui_ui::text_el(ui, kui::tr(ui, "Workspace URL", "工作区地址"))
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong)
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Changing it breaks links people have saved", "修改后他人已收藏的链接将失效"))
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted)
                    )
            )
            .child(slug_box);
        row_slug = if narrow {
            row_slug.flex_col().items_stretch().gap(10.0)
        } else {
            row_slug.flex_row().items_center().justify_between().gap(24.0)
        };

        let ws_card = kui_ui::div(ui)
            .id_u64(key(base, "workspace-card"))
            .role(kgpui::Role.Region)
            .aria_label(kui::tr(ui, "Workspace", "工作区"))
            .w_full()
            .mt(24.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .child(row_icon)
            .child(row_name)
            .child(row_slug);

        // Section 2: Company context
        let ctx_box_border = if ctx_over {
            p.red.opacity(0.65)
        } else if ctx_focused {
            p.focus
        } else if ctx_hovered {
            hover_border
        } else {
            input_border
        };
        let expand_svg = if s.context_expanded { COLLAPSE_SVG } else { EXPAND_SVG };
        let expand_aria = if s.context_expanded {
            kui::tr(ui, "Less room", "收起输入框")
        } else {
            kui::tr(ui, "More room", "展开输入框")
        };
        let ctx_ph = kui::tr(
            ui,
            "E.g. We have three business units – Sales, Operations and Finance. Common terms: CRM (customer relationship management), SLA (service level agreement). Regional leads escalate to the COO.",
            "例如：公司下设商务、运营与财务三个业务部门。常用术语：CRM（客户关系管理）、SLA（服务等级协议）。区域负责人向 COO 汇报。",
        );
        let ctx_inner_h = max(24.0, ctx_box_h - 16.0);
        let ctx_count_buf = format_char_count(ctx_chars);
        let ctx_count_str = str(ctx_count_buf, " / 2,000");

        let ctx_section = kui_ui::div(ui)
            .w_full()
            .mt(36.0)
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Company context", "公司背景"))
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
                        "Added to every chat in this workspace, so the assistant already knows how your company works. Keep it short – it counts toward every message.",
                        "会自动附加到当前工作区的每次对话中，让助手了解你们的业务运作方式。请保持简短——它会计入每条消息的上下文。",
                    ),
                )
                .max_w(620.0)
                .mt(2.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.muted)
            )
            .child(
                kui_ui::div(ui)
                    .mt(12.0)
                    .w_full()
                    .flex_col()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(ctx_box_eid)
                            .relative()
                            .w_full()
                            .h(ctx_box_h)
                            .py_pad(7.0)
                            .pl(10.0)
                            .pr(36.0)
                            .rounded(8.0)
                            .bg(input_surface)
                            .border_1()
                            .border_color(ctx_box_border)
                            .overflow_hidden()
                            .flex_col()
                            .child(kui::long_input_multi(
                                ui,
                                s.context_ed,
                                ctx_ph,
                                13.0,
                                20.0,
                                ctx_inner_h,
                                ctx_inner_h,
                                p.ink,
                                p.muted,
                                p.accent_soft,
                            ))
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(key(base, "expand-context"))
                                    .role(kgpui::Role.Button)
                                    .aria_label(expand_aria)
                                    .tab_index(0)
                                    .absolute()
                                    .top(4.0)
                                    .right(4.0)
                                    .size(26.0)
                                    .rounded(5.0)
                                    .flex_row()
                                    .items_center()
                                    .justify_center()
                                    .cursor_pointer()
                                    .hover_bg(p.hover)
                                    .focus_ring(p.focus)
                                    .child(kui_ui::svg_el(ui, expand_svg, 15.0, 24.0, p.muted))
                            )
                    )
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .justify_between()
                            .gap(12.0)
                            .child(
                                kui_ui::text_el(
                                    ui,
                                    if ctx_over {
                                        kui::tr(
                                            ui,
                                            "Company context is over the 2,000-character limit.",
                                            "公司背景已超出 2,000 字上限。",
                                        )
                                    } else {
                                        kui::tr(
                                            ui,
                                            "Two or three short paragraphs work best: what the company does, how it's organised and the terms people use. Leave out slogans and history.",
                                            "建议写两到三段简短说明：主营业务、组织架构及常用术语，无需口号与发展历史。",
                                        )
                                    },
                                )
                                .flex_1()
                                .min_w_0()
                                .text_size(12.0)
                                .line_height(16.0)
                                .text_color(if ctx_over { p.red_ink } else { p.muted })
                            )
                            .child(
                                kui_ui::text_el(ui, ctx_count_str)
                                    .flex_none()
                                    .text_size(12.0)
                                    .line_height(16.0)
                                    .text_color(if ctx_over {
                                        p.red
                                    } else if ctx_chars == MAX_CONTEXT_CHARS {
                                        p.muted
                                    } else {
                                        p.faint
                                    })
                                    .whitespace_nowrap()
                            )
                    )
            );

        // Section 3: Danger zone
        let ws_display: const u8[:] = if trim_slice(s.saved.name).len > 0 { s.saved.name } else { "Acme" };
        let danger_sub = if ui.chinese {
            str(ws_display, " 的全部对话、文件与智能体将对所有成员不可恢复删除。")
        } else {
            str("All chats, files and agents of ", ws_display, " go for good, for every member.")
        };

        let danger_trigger = kui_ui::div(ui)
            .id_u64(key(base, "delete-trigger"))
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Delete workspace", "删除工作区"))
            .tab_index(0)
            .h(30.0)
            .pl(10.0)
            .pr(12.0)
            .flex_none()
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
            .child(kui::pro_icon(ui, kui::ProIcon.Trash, 14.0, p.red))
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Delete workspace", "删除工作区"))
                    .text_size(13.0)
                    .font_medium()
                    .text_color(p.red)
                    .whitespace_nowrap()
            );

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
                        kui_ui::text_el(ui, kui::tr(ui, "Delete workspace", "删除工作区"))
                            .text_size(13.0)
                            .line_height(20.0)
                            .font_medium()
                            .text_color(p.strong)
                    )
                    .child(
                        kui_ui::text_el(ui, danger_sub)
                            .text_size(12.0)
                            .line_height(16.0)
                            .text_color(p.muted)
                    )
            )
            .child(danger_trigger);
        danger_row = if narrow {
            danger_row.flex_col().items_stretch().gap(10.0)
        } else {
            danger_row.flex_row().items_center().justify_between().gap(24.0)
        };

        var danger_card = kui_ui::div(ui)
            .id_u64(key(base, "danger-card"))
            .role(kgpui::Role.Region)
            .aria_label(kui::tr(ui, "Danger zone", "危险操作"))
            .w_full()
            .mt(12.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .child(danger_row);

        let del_fold_amt = kui::pro_phase(ui, key(base, "delete-confirm-fold-phase"), s.delete_open, 0.22, 0.16);
        if del_fold_amt > 0.001 {
            let can_delete = s.can_confirm_delete();
            let del_border = if del_focused { p.focus } else { input_border };
            let solid_red = kui_ui::rgb(0xf04438);
            let solid_red_hover = kui_ui::rgb(0xc4320a);
            let confirm_lbl = str(kui::tr(ui, "Delete", "删除"), " ", ws_display);

            var confirm_btn = kui_ui::div(ui)
                .id_u64(key(base, "confirm-delete-btn"))
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Confirm delete workspace", "确认不可恢复删除工作区"))
                .tab_index(if can_delete { 0 } else { -1 })
                .h(30.0)
                .px_pad(12.0)
                .flex_none()
                .rounded(8.0)
                .bg(solid_red)
                .flex_row()
                .items_center()
                .justify_center()
                .gap(6.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Trash, 14.0, kgpui::white()))
                .child(
                    kui_ui::text_el(ui, confirm_lbl)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(kgpui::white())
                        .whitespace_nowrap()
                );
            if can_delete {
                confirm_btn = confirm_btn.cursor_pointer().hover_bg(solid_red_hover).focus_ring(p.focus);
            } else {
                confirm_btn = confirm_btn.opacity(0.40);
            }

            var del_input_wrap = kui_ui::div(ui)
                .id_u64(del_box_eid)
                .h(32.0)
                .px_pad(10.0)
                .rounded(7.0)
                .bg(input_surface)
                .border_1()
                .border_color(del_border)
                .flex_row()
                .items_center()
                .child(kui::input_line(
                    ui,
                    s.delete_ed,
                    ws_display,
                    13.0,
                    30.0,
                    p.ink,
                    p.muted,
                    p.accent_soft,
                ));
            del_input_wrap = if narrow { del_input_wrap.w_full() } else { del_input_wrap.w(260.0) };

            var delete_drawer = kui_ui::div(ui)
                .w_full()
                .pt(12.0)
                .pb(14.0)
                .pl(if narrow { 14.0 } else { 16.0 })
                .pr(if narrow { 14.0 } else { 12.0 })
                .border_t_1()
                .border_color(p.line)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w_0()
                        .flex_col()
                        .gap(6.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .flex_wrap()
                                .items_center()
                                .gap(4.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Type", "输入")).text_size(12.5).text_color(p.muted))
                                .child(kui_ui::text_el(ui, ws_display).text_size(12.5).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "to confirm", "以确认删除")).text_size(12.5).text_color(p.muted))
                        )
                        .child(del_input_wrap)
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(sg_btn(
                            ui,
                            key(base, "cancel-delete-btn"),
                            kui::tr(ui, "Cancel", "取消"),
                            false,
                            kui::ProIcon.Close,
                            kui::ProBtnStyle.Secondary,
                            true,
                        ))
                        .child(confirm_btn)
                );
            delete_drawer = if narrow {
                delete_drawer.flex_col().items_stretch().gap(10.0)
            } else {
                delete_drawer.flex_row().items_end().justify_between().gap(16.0)
            };

            danger_card = danger_card.child(kui::pro_fold(
                ui,
                key(base, "delete-confirm-fold"),
                del_fold_amt,
                if narrow { 116.0 } else { 78.0 },
                delete_drawer,
            ));
        }

        let danger_section = kui_ui::div(ui)
            .w_full()
            .mt(36.0)
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Danger zone", "危险操作"))
                    .text_size(14.0)
                    .line_height(20.0)
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(danger_card);

        kui_ui::div(ui)
            .w_full()
            .max_w(760.0)
            .flex_col()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "General", "常规"))
                    .text_size(24.0)
                    .line_height(32.0)
                    .font_medium()
                    .text_color(p.strong)
            )
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Set up the basics of your workspace.", "设置工作区的基础信息。"))
                    .mt(4.0)
                    .text_size(13.0)
                    .line_height(20.0)
                    .text_color(p.text)
            )
            .child(ws_card)
            .child(ctx_section)
            .child(danger_section)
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
                .pt(top_pad)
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
                    .items_center()
                )
        );

    // Floating Save / Discard bar with smooth pro_phase presence (1:1 with Rust pro_presence)
    let dirty_amt = kui::pro_phase(ui, key(base, "dirty-bar-pres"), dirty, 0.22, 0.18);
    if dirty_amt > 0.001 {
        let can_save = s.draft.is_valid();
        var save_wrap = kui_ui::div(ui)
            .flex_none()
            .child(sg_btn(
                ui,
                key(base, "save-btn"),
                kui::tr(ui, "Save changes", "保存更改"),
                false,
                kui::ProIcon.Check,
                kui::ProBtnStyle.Primary,
                true,
            ));
        if !can_save {
            save_wrap = save_wrap.opacity(0.45);
        }
        let dirty_inner = kui_ui::div(ui)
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
                    .whitespace_nowrap()
            )
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .child(sg_btn(
                        ui,
                        key(base, "discard-btn"),
                        kui::tr(ui, "Discard", "放弃"),
                        false,
                        kui::ProIcon.Undo,
                        kui::ProBtnStyle.Ghost,
                        true,
                    ))
                    .child(save_wrap)
            );

        page = page.child(
            kui_ui::div(ui)
                .id_u64(key(base, "dirty-bar"))
                .role(kgpui::Role.Region)
                .aria_label(kui::tr(ui, "Unsaved changes", "未保存更改"))
                .absolute()
                .bottom(16.0 - 10.0 * (1.0 - dirty_amt))
                .left(0.0)
                .right(0.0)
                .opacity(dirty_amt)
                .flex_row()
                .justify_center()
                .px_pad(16.0)
                .child(dirty_inner)
        );
    }

    // Auto-dismissing bottom-right toast banner with hover pause
    if s.toast_kind != 0 {
        let tmsg = toast_message(ui, s.toast_kind);
        page = page.child(kui::pro_timed_toast(ui, key(base, "toast"), s.toast_timer, tmsg));
    }

    page
}

// --- Top-Level Screen Render (Full AppShell Settings Preset + Standalone Mode) ---

fn render(s: SettingsGeneralScreen&, ui: kui_ui::Ui&) -> kui_ui::El {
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

    // Exact Settings sidebar groups & icons matching settings_general.rs & reference screenshot:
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

    let ws_str: const u8[:] = if trim_slice(s.saved.name).len > 0 { s.saved.name } else { "Acme" };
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
        s.emit(SettingsGeneralEvent.Navigate { label: buf64(s.shell.last_event_arg) });
    } else if s.shell.last_event == kui::AppShellEvent.Back {
        s.emit(SettingsGeneralEvent.Navigate { label: buf64("Back to app") });
    }
    root
}

// --- Session-Isolated Preview Demo ---

var previews: SettingsGeneralScreen[16] = [SettingsGeneralScreen {}; 16];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let slot = if ui.preview_slot >= 0 && ui.preview_slot < 16 { ui.preview_slot } else { 0 };
    let s .= previews[slot];
    if ui.begin_demo("settings-general:preview") {
        init_screen(s, "settings-general");
    }
    s.render(ui)
}
