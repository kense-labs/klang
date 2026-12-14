// SettingsProfile — Personal profile settings screen with avatar upload, identity fields,
// role/timezone/week-start selectors, 500-char personal context, and inline password setup.
// Faithful pure-K source-to-source port of KUI registry/src/components/settings_profile.rs.

namespace kui_settings_profile;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

let MAX_PERSONAL_CONTEXT_CHARS: i64 = 500;

let INFO_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12 16V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.125 8.25H12M12.25 8.25C12.25 8.11193 12.1381 8 12 8C11.8619 8 11.75 8.11193 11.75 8.25C11.75 8.38807 11.8619 8.5 12 8.5C12.1381 8.5 12.25 8.38807 12.25 8.25Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";

enum WeekStart {
    Monday,
    Sunday,
    Saturday,
}

enum OpenMenu {
    None,
    Role,
    Timezone,
    WeekStart,
}

enum SettingsProfileEvent {
    None,
    Save,
    PasswordUpdated,
    LearnMore,
    Navigate,
}

struct ProfileValues {
    first_name: u8[..256] = [],
    last_name: u8[..256] = [],
    email: u8[..256] = [],
    role_idx: i64 = -1, // -1 = none, 0..7 = ROLE_OPTIONS
    tz_idx: i64 = 0,    // 0..7 = TIMEZONE_OPTIONS (0 = Europe/Vienna)
    week_start: WeekStart = WeekStart.Monday,
    context: u8[..256] = [],
    avatar_preset: i64 = 0, // 0=none, 1=ocean, 2=emerald, 3=amber, 4=violet
    has_password: bool = false,
}

struct State {
    id_str: const u8[:],
    workspace: const u8[:] = "Acme",
    saved: ProfileValues = ProfileValues {},
    draft: ProfileValues = ProfileValues {},
    avatar_cycle: i64 = 0,
    open_menu: OpenMenu = OpenMenu.None,
    email_editing: bool = false,
    password_open: bool = false,
    password_draft: u8[..256] = [],
    password_revealed: bool = false,
    toast_kind: i64 = 0, // 0=none, 1=saved, 2=avatar_up, 3=avatar_rm, 4=role, 5=tz, 6=week, 7=pw, 8=learn_more
    active_nav: i64 = 0, // 0=Profile
    sidebar_open: bool = true,
}

fn buf_from(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = min(s.len, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn week_from_int(v: i64) -> WeekStart {
    if v == 1 { return WeekStart.Sunday; }
    if v == 2 { return WeekStart.Saturday; }
    WeekStart.Monday
}

fn week_to_int(w: WeekStart) -> i64 {
    match w {
        Monday => 0,
        Sunday => 1,
        Saturday => 2,
    }
}

fn week_label(ui: const kui_ui::Ui&, w: WeekStart) -> const u8[:] {
    match w {
        Monday => kui::tr(ui, "Monday", "星期一"),
        Sunday => kui::tr(ui, "Sunday", "星期日"),
        Saturday => kui::tr(ui, "Saturday", "星期六"),
    }
}

fn role_label(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Product & design", "产品与设计"); }
    if idx == 1 { return kui::tr(ui, "Engineering", "研发工程"); }
    if idx == 2 { return kui::tr(ui, "Research & data", "研究与数据"); }
    if idx == 3 { return kui::tr(ui, "Marketing & sales", "市场与商务"); }
    if idx == 4 { return kui::tr(ui, "Operations", "运营支持"); }
    if idx == 5 { return kui::tr(ui, "Finance & legal", "财务与法务"); }
    if idx == 6 { return kui::tr(ui, "Founder & leadership", "创始人与管理"); }
    if idx == 7 { return kui::tr(ui, "Other", "其他"); }
    kui::tr(ui, "Choose your role", "选择你的角色")
}

fn tz_label(idx: i64) -> const u8[:] {
    let tzs: const u8[:][8] = [
        "Europe/Vienna",
        "Europe/London",
        "Europe/Berlin",
        "America/New_York",
        "America/Los_Angeles",
        "Asia/Tokyo",
        "Asia/Singapore",
        "UTC",
    ];
    tzs[clamp(idx, 0, 7)]
}

fn has_valid_email(s: const u8[:]) -> bool {
    if s.len < 3 { return false; }
    var at_pos: i64 = -1;
    for i in 0..s.len {
        if s[i] == '@' {
            at_pos = i;
            break;
        }
    }
    at_pos > 0 && at_pos < s.len - 1
}

fn trim_non_empty(s: const u8[:]) -> bool {
    for b in s {
        if b != ' ' && b != '\t' && b != '\n' && b != '\r' { return true; }
    }
    false
}

fn profile_equal(a: const ProfileValues&, b: const ProfileValues&) -> bool {
    a.first_name == b.first_name
        && a.last_name == b.last_name
        && a.email == b.email
        && a.context == b.context
}

fn new(id: const u8[:] = "settings-profile") -> State {
    let init = ProfileValues {
        first_name: buf_from("Alex"),
        last_name: buf_from("Morgan"),
        email: buf_from("alex@acme.com"),
        role_idx: -1,
        tz_idx: 0,
        week_start: WeekStart.Monday,
        context: buf_from(""),
        avatar_preset: 0,
        has_password: false,
    };
    State {
        id_str: id,
        workspace: "Acme",
        saved: init,
        draft: init,
        avatar_cycle: 0,
        open_menu: OpenMenu.None,
        email_editing: false,
        password_open: false,
        password_draft: [],
        password_revealed: false,
        toast_kind: 0,
        active_nav: 0,
        sidebar_open: true,
    }
}

fn render_inline_field(
    ui: kui_ui::Ui&,
    eid: u64,
    buf: u8[..256]&,
    placeholder: const u8[:],
    multi: bool = false,
    read_only: bool = false,
    masked: bool = false,
) -> kui_ui::El, kui::EditEvent {
    let p = kui::pro_palette();
    var ed = kui::Editor {
        id: eid,
        mode: if masked { kui::InputMode.Password } else if multi { kui::InputMode.Multi } else { kui::InputMode.Single },
        placeholder: placeholder,
        value: buf,
        cursor: buf.len,
        masked: masked,
        read_only: read_only,
        ..
    };
    let ev = ed.handle_input(ui);
    buf = ed.value;
    let focused = ui.is_focused(eid) && !read_only;
    let empty = buf.len == 0;

    var masked_disp: u8[..256] = [];
    if !empty && masked {
        let cnt = min(buf.len, 40);
        for _ in 0..cnt { masked_disp.append("•"); }
    }
    let shown: const u8[:] = if empty { placeholder } else if masked { masked_disp } else { buf };
    let tcol = if empty { p.faint } else if read_only { p.muted } else { p.ink };

    var box = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.TextInput)
        .aria_label(placeholder)
        .tab_index(if read_only { -1 } else { 0 })
        .flex_1()
        .min_w(0.0)
        .h_full()
        .flex_row()
        .items_center()
        .overflow_hidden();
    if !read_only { box = box.cursor_text(); }

    var txt = kui_ui::text_el(ui, shown).text_size(13.0).text_color(tcol);
    if !multi { txt = txt.whitespace_nowrap().truncate(); }
    box = box.child(txt);
    if focused {
        box = box.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).flex_none().bg(p.focus));
    }
    return box, ev;
}

fn settings_nav_items(ui: const kui_ui::Ui&) -> kui::ShellNavItem[9] {
    [
        kui::ShellNavItem { id: "profile", label: kui::tr(ui, "Profile", "个人资料"), icon: kui::ProIcon.User, badge: "" },
        kui::ShellNavItem { id: "preferences", label: kui::tr(ui, "Preferences", "偏好设置"), icon: kui::ProIcon.Sliders, badge: "" },
        kui::ShellNavItem { id: "notifications", label: kui::tr(ui, "Notifications", "通知"), icon: kui::ProIcon.Bell, badge: "" },
        kui::ShellNavItem { id: "privacy", label: kui::tr(ui, "Privacy", "隐私"), icon: kui::ProIcon.Shield, badge: "" },
        kui::ShellNavItem { id: "general", label: kui::tr(ui, "General", "常规"), icon: kui::ProIcon.Settings, badge: "" },
        kui::ShellNavItem { id: "members", label: kui::tr(ui, "Members", "成员与团队"), icon: kui::ProIcon.Users, badge: "" },
        kui::ShellNavItem { id: "models", label: kui::tr(ui, "Models", "模型"), icon: kui::ProIcon.Building, badge: "" },
        kui::ShellNavItem { id: "security", label: kui::tr(ui, "Security", "安全"), icon: kui::ProIcon.KeyLock, badge: "" },
        kui::ShellNavItem { id: "billing", label: kui::tr(ui, "Billing", "账单与订阅"), icon: kui::ProIcon.CreditCard, badge: "" },
    ]
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 860.0;
    let field_w: f32 = if narrow { 205.0 } else { 240.0 };

    let fn_eid = kui_ui::eid_child(base, "first-name");
    let ln_eid = kui_ui::eid_child(base, "last-name");
    let em_eid = kui_ui::eid_child(base, "email-ed");
    let ctx_eid = kui_ui::eid_child(base, "context-ed");
    let pw_eid = kui_ui::eid_child(base, "pw-ed");
    let learn_eid = kui_ui::eid_child(base, "learn-more");
    let rm_av_eid = kui_ui::eid_child(base, "remove-avatar");
    let role_trg_eid = kui_ui::eid_child(base, "role-select");
    let tz_trg_eid = kui_ui::eid_child(base, "tz-select");
    let week_trg_eid = kui_ui::eid_child(base, "week-select");
    let reveal_pw_eid = kui_ui::eid_child(base, "reveal-password");

    let fn_el, fn_ev = render_inline_field(ui, fn_eid, st.draft.first_name, "Alex", false, false, false);
    let ln_el, ln_ev = render_inline_field(ui, ln_eid, st.draft.last_name, "Morgan", false, false, false);
    let em_el, em_ev = render_inline_field(ui, em_eid, st.draft.email, "alex@acme.com", false, !st.email_editing, false);
    let ctx_ph = kui::tr(
        ui,
        "E.g. I lead product at a small team, prefer short answers and write in British English.",
        "例如：我在小型团队负责产品，偏好简短回答，习惯使用地道专业表达。",
    );
    let ctx_el, _ = render_inline_field(ui, ctx_eid, st.draft.context, ctx_ph, true, false, false);
    let pw_el, pw_ev = render_inline_field(
        ui,
        pw_eid,
        st.password_draft,
        kui::tr(ui, "At least 8 characters", "至少 8 个字符"),
        false,
        false,
        !st.password_revealed,
    );

    if ui.was_clicked(learn_eid) { st.toast_kind = 8; }
    if ui.was_clicked(rm_av_eid) && st.draft.avatar_preset != 0 {
        st.draft.avatar_preset = 0;
        st.saved.avatar_preset = 0;
        st.toast_kind = 3;
    }
    if ui.was_clicked(role_trg_eid) {
        st.open_menu = if st.open_menu == OpenMenu.Role { OpenMenu.None } else { OpenMenu.Role };
    }
    if ui.was_clicked(tz_trg_eid) {
        st.open_menu = if st.open_menu == OpenMenu.Timezone { OpenMenu.None } else { OpenMenu.Timezone };
    }
    if ui.was_clicked(week_trg_eid) {
        st.open_menu = if st.open_menu == OpenMenu.WeekStart { OpenMenu.None } else { OpenMenu.WeekStart };
    }
    if ui.was_clicked(reveal_pw_eid) {
        st.password_revealed = !st.password_revealed;
    }

    // Handle dropdown option selections
    if st.open_menu == OpenMenu.Role {
        for i in 0..8 {
            if ui.was_clicked(kui_ui::eid_index(base, 100 + i)) {
                st.draft.role_idx = i;
                st.saved.role_idx = i;
                st.open_menu = OpenMenu.None;
                st.toast_kind = 4;
            }
        }
    } else if st.open_menu == OpenMenu.Timezone {
        for i in 0..8 {
            if ui.was_clicked(kui_ui::eid_index(base, 200 + i)) {
                st.draft.tz_idx = i;
                st.saved.tz_idx = i;
                st.open_menu = OpenMenu.None;
                st.toast_kind = 5;
            }
        }
    } else if st.open_menu == OpenMenu.WeekStart {
        for i in 0..3 {
            if ui.was_clicked(kui_ui::eid_index(base, 300 + i)) {
                let d = week_from_int(i);
                st.draft.week_start = d;
                st.saved.week_start = d;
                st.open_menu = OpenMenu.None;
                st.toast_kind = 6;
            }
        }
    }

    let upload_btn, upload_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-upload-avatar"),
        kui::ProIcon.Upload,
        kui::tr(ui, "Upload", "上传"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    if upload_hit {
        st.avatar_cycle = (st.avatar_cycle % 4) + 1;
        st.draft.avatar_preset = st.avatar_cycle;
        st.saved.avatar_preset = st.avatar_cycle;
        st.toast_kind = 2;
    }

    let fn_invalid = !trim_non_empty(st.draft.first_name);
    let em_invalid = !has_valid_email(st.draft.email);
    let ctx_chars = st.draft.context.len;
    let ctx_over = ctx_chars > MAX_PERSONAL_CONTEXT_CHARS;
    let can_save = !fn_invalid && !em_invalid && !ctx_over;
    let dirty = !profile_equal(st.draft, st.saved);

    let email_btn, email_btn_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-email-btn"),
        if st.email_editing { kui::tr(ui, "Save", "保存") } else { kui::tr(ui, "Change", "修改") },
        if st.email_editing { kui::ProBtnStyle.Primary } else { kui::ProBtnStyle.Secondary },
        28.0,
    );
    if email_btn_hit {
        if st.email_editing {
            if can_save && dirty {
                st.saved = st.draft;
                st.toast_kind = 1;
            }
            st.email_editing = false;
        } else {
            st.email_editing = true;
            ui.set_focus(em_eid, false);
        }
    }

    if (fn_ev == kui::EditEvent.Submitted || ln_ev == kui::EditEvent.Submitted || em_ev == kui::EditEvent.Submitted) && can_save && dirty {
        st.saved = st.draft;
        st.email_editing = false;
        st.toast_kind = 1;
    }

    let pw_toggle_btn, pw_toggle_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-toggle-pw"),
        if st.draft.has_password { kui::tr(ui, "Change password", "修改密码") } else { kui::tr(ui, "Add password", "设置密码") },
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    if pw_toggle_hit {
        st.password_open = !st.password_open;
    }

    let pw_ready = st.password_draft.len >= 8;
    let pw_cancel_btn, pw_cancel_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-cancel-pw"),
        kui::tr(ui, "Cancel", "取消"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    let pw_save_btn, pw_save_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-save-pw"),
        kui::tr(ui, "Save password", "保存密码"),
        kui::ProBtnStyle.Primary,
        28.0,
    );
    if pw_cancel_hit || (pw_ev == kui::EditEvent.Cancelled && st.password_open) {
        st.password_open = false;
        st.password_draft.resize(0);
    }
    if (pw_save_hit || pw_ev == kui::EditEvent.Submitted) && pw_ready {
        st.draft.has_password = true;
        st.saved.has_password = true;
        st.password_open = false;
        st.password_draft.resize(0);
        st.toast_kind = 7;
    }

    let discard_btn, discard_hit = kui::pro_btn(ui, str(st.id_str, "-discard"), kui::tr(ui, "Discard", "放弃"), kui::ProBtnStyle.Ghost, 28.0);
    let save_btn, save_hit = kui::pro_btn(ui, str(st.id_str, "-save"), kui::tr(ui, "Save changes", "保存更改"), kui::ProBtnStyle.Primary, 28.0);
    if discard_hit {
        st.draft = st.saved;
        st.email_editing = false;
    }
    if save_hit && can_save && dirty {
        st.saved = st.draft;
        st.email_editing = false;
        st.toast_kind = 1;
    }

    let input_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let readonly_surface = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
    let input_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };

    // Avatar 40x40
    let full_name = str(st.draft.first_name, " ", st.draft.last_name);
    let initials = kui::person_initials(full_name);
    var av_bg = p.accent_soft;
    var av_fg = p.accent_info;
    if st.draft.avatar_preset == 1 {
        av_bg = p.blue.opacity(0.18); av_fg = p.blue;
    } else if st.draft.avatar_preset == 2 {
        av_bg = p.green_soft; av_fg = p.green_ink;
    } else if st.draft.avatar_preset == 3 {
        av_bg = p.amber_soft; av_fg = p.amber_ink;
    } else if st.draft.avatar_preset == 4 {
        av_bg = p.purple.opacity(0.16); av_fg = p.purple;
    }

    var avatar_wrap = kui_ui::div(ui)
        .relative().size(40.0).flex_none()
        .child(
            kui_ui::div(ui).size_full().rounded_full().bg(av_bg)
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, if initials.len > 0 { initials } else { "AM" }).text_size(13.0).font_medium().text_color(av_fg))
        );
    if st.draft.avatar_preset != 0 {
        avatar_wrap = avatar_wrap.child(
            kui_ui::div(ui)
                .id_u64(rm_av_eid).role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Remove profile picture", "移除个人头像"))
                .tab_index(0).absolute().top(-3.0).right(-3.0).size(18.0).rounded_full()
                .bg(p.card).border_1().border_color(p.line_strong)
                .flex_row().items_center().justify_center().cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.muted))
        );
    }

    // Header + Learn more + info banner
    let header_block = kui_ui::div(ui).w_full().flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Profile", "个人资料")).text_size(22.0).font_medium().text_color(p.strong))
        .child(
            kui_ui::div(ui).mt(3.0).flex_row().items_center().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Manage your personal details.", "管理你的个人信息。")).text_size(13.0).text_color(p.text))
                .child(
                    kui_ui::div(ui).id_u64(learn_eid).role(kgpui::Role.Button).tab_index(0)
                        .border_b_1().border_color(p.line_strong).cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Learn more", "了解更多")).text_size(12.5).text_color(p.text).whitespace_nowrap())
                )
        );

    let note_banner = kui_ui::div(ui)
        .w_full().mt(16.0).py_pad(9.0).px_pad(12.0).rounded(10.0)
        .bg(frame_bg).border_1().border_color(p.line)
        .flex_row().items_center().gap(8.0)
        .child(kui_ui::svg_el(ui, INFO_CIRCLE_SVG, 15.0, 24.0, p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Changes to your profile apply to all of your workspaces.", "对个人资料的修改将应用于你所在的全部工作区。")).flex_1().min_w(0.0).text_size(12.5).text_color(p.text));

    // Role selector + inline dropdown panel
    let role_open = st.open_menu == OpenMenu.Role;
    var role_col = kui_ui::div(ui).w(field_w).flex_none().flex_col().gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(role_trg_eid).role(kgpui::Role.ComboBox).tab_index(0).expanded(role_open)
                .w_full().h(32.0).pl(10.0).pr(8.0).rounded(7.0)
                .bg(input_surface).border_1().border_color(if role_open { p.focus } else { input_border })
                .flex_row().items_center().gap(8.0).cursor_pointer()
                .child(kui_ui::text_el(ui, role_label(ui, st.draft.role_idx)).flex_1().min_w(0.0).text_size(13.0).text_color(if st.draft.role_idx < 0 { p.faint } else { p.ink }).whitespace_nowrap().truncate())
                .child(kui::pro_icon(ui, if role_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.0, p.muted))
        );
    if role_open {
        var rlist = kui_ui::div(ui).w_full().p(4.0).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(1.0);
        for i in 0..8 {
            let sel = st.draft.role_idx == i;
            var opt = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 100 + i)).role(kgpui::Role.ListBoxOption).selected(sel)
                .h(28.0).px_pad(8.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().justify_between().gap(6.0)
                .child(kui_ui::text_el(ui, role_label(ui, i)).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate());
            if sel { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            rlist = rlist.child(opt);
        }
        role_col = role_col.child(rlist);
    }

    // Profile card
    let profile_card = kui_ui::div(ui)
        .w_full().mt(14.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0).flex_row().items_center().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Profile picture", "个人头像")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "PNG, JPEG or GIF, under 10 MB", "支持 PNG、JPEG 或 GIF，小于 10 MB")).text_size(12.0).text_color(p.muted))
                )
                .child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0).child(avatar_wrap).child(upload_btn))
        )
        .child(
            kui_ui::div(ui).min_h(52.0).py_pad(9.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line).flex_row().items_center().justify_between().gap(16.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "First name", "名字")).text_size(13.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::div(ui).w(field_w).flex_none().h(32.0).px_pad(10.0).rounded(7.0)
                        .bg(input_surface).border_1().border_color(if fn_invalid { p.red.opacity(0.65) } else if ui.is_focused(fn_eid) { p.focus } else { input_border })
                        .flex_row().items_center().child(fn_el)
                )
        )
        .child(
            kui_ui::div(ui).min_h(52.0).py_pad(9.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line).flex_row().items_center().justify_between().gap(16.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Last name", "姓")).text_size(13.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::div(ui).w(field_w).flex_none().h(32.0).px_pad(10.0).rounded(7.0)
                        .bg(input_surface).border_1().border_color(if ui.is_focused(ln_eid) { p.focus } else { input_border })
                        .flex_row().items_center().child(ln_el)
                )
        )
        .child(
            kui_ui::div(ui).min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line).flex_row().items_start().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Role", "职位角色")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Helps tailor suggestions to your work", "帮助根据你的工作内容优化建议")).text_size(12.0).text_color(p.muted))
                )
                .child(role_col)
        )
        .child(
            kui_ui::div(ui).min_h(54.0).py_pad(9.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line).flex_row().items_center().justify_between().gap(16.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Email", "电子邮箱")).text_size(13.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0)
                        .child(
                            kui_ui::div(ui).w(if narrow { 160.0 } else { 196.0 }).flex_none().h(32.0).px_pad(10.0).rounded(7.0)
                                .bg(if st.email_editing { input_surface } else { readonly_surface })
                                .border_1().border_color(if em_invalid && st.email_editing { p.red.opacity(0.65) } else if ui.is_focused(em_eid) && st.email_editing { p.focus } else { p.line })
                                .flex_row().items_center().child(em_el)
                        )
                        .child(email_btn)
                )
        );

    // Time preferences section
    let tz_open = st.open_menu == OpenMenu.Timezone;
    var tz_col = kui_ui::div(ui).w(field_w).flex_none().flex_col().gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(tz_trg_eid).role(kgpui::Role.ComboBox).tab_index(0).expanded(tz_open)
                .w_full().h(32.0).pl(10.0).pr(8.0).rounded(7.0)
                .bg(input_surface).border_1().border_color(if tz_open { p.focus } else { input_border })
                .flex_row().items_center().gap(8.0).cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted))
                .child(kui_ui::text_el(ui, tz_label(st.draft.tz_idx)).flex_1().min_w(0.0).text_size(13.0).text_color(p.ink).whitespace_nowrap().truncate())
                .child(kui::pro_icon(ui, if tz_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.0, p.muted))
        );
    if tz_open {
        var tlist = kui_ui::div(ui).w_full().p(4.0).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(1.0);
        for i in 0..8 {
            let sel = st.draft.tz_idx == i;
            var opt = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 200 + i)).role(kgpui::Role.ListBoxOption).selected(sel)
                .h(28.0).px_pad(8.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().justify_between().gap(6.0)
                .child(kui_ui::text_el(ui, tz_label(i)).text_size(12.5).text_color(p.ink).whitespace_nowrap().truncate());
            if sel { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            tlist = tlist.child(opt);
        }
        tz_col = tz_col.child(tlist);
    }

    let week_open = st.open_menu == OpenMenu.WeekStart;
    var week_col = kui_ui::div(ui).w(field_w).flex_none().flex_col().gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(week_trg_eid).role(kgpui::Role.ComboBox).tab_index(0).expanded(week_open)
                .w_full().h(32.0).pl(10.0).pr(8.0).rounded(7.0)
                .bg(input_surface).border_1().border_color(if week_open { p.focus } else { input_border })
                .flex_row().items_center().gap(8.0).cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Calendar, 15.0, p.muted))
                .child(kui_ui::text_el(ui, week_label(ui, st.draft.week_start)).flex_1().min_w(0.0).text_size(13.0).text_color(p.ink).whitespace_nowrap().truncate())
                .child(kui::pro_icon(ui, if week_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.0, p.muted))
        );
    if week_open {
        var wlist = kui_ui::div(ui).w_full().p(4.0).rounded(9.0).bg(p.card).border_1().border_color(p.line_strong).shadow_md().flex_col().gap(1.0);
        for i in 0..3 {
            let d = week_from_int(i);
            let sel = st.draft.week_start == d;
            var opt = kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 300 + i)).role(kgpui::Role.ListBoxOption).selected(sel)
                .h(28.0).px_pad(8.0).rounded(6.0).cursor_pointer()
                .bg(if sel { p.select } else { kgpui::transparent_black() }).hover_bg(p.hover)
                .flex_row().items_center().justify_between().gap(6.0)
                .child(kui_ui::text_el(ui, week_label(ui, d)).text_size(12.5).text_color(p.ink).whitespace_nowrap());
            if sel { opt = opt.child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.ink)); }
            wlist = wlist.child(opt);
        }
        week_col = week_col.child(wlist);
    }

    let time_section = kui_ui::div(ui).w_full().mt(24.0).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Time preferences", "时间偏好")).text_size(14.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Used for reminders, schedules and reports.", "用于提醒、定时任务与统计报表。")).text_size(12.5).text_color(p.muted).mt(2.0))
        .child(
            kui_ui::div(ui).w_full().mt(10.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col()
                .child(
                    kui_ui::div(ui).min_h(54.0).py_pad(9.0).pl(16.0).pr(12.0).flex_row().items_start().justify_between().gap(16.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Timezone", "时区")).text_size(13.0).font_medium().text_color(p.strong).pt(6.0))
                        .child(tz_col)
                )
                .child(
                    kui_ui::div(ui).min_h(54.0).py_pad(9.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line).flex_row().items_start().justify_between().gap(16.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Start week on", "每周起始日")).text_size(13.0).font_medium().text_color(p.strong).pt(6.0))
                        .child(week_col)
                )
        );

    // Personal context section
    let personal_ctx = kui_ui::div(ui).w_full().mt(24.0).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Personal context", "个人背景")).text_size(14.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Describe what you do and how you work, so the assistant can adapt to you.", "描述你的职责与工作习惯，让助手更好地配合你。")).text_size(12.5).text_color(p.muted).mt(2.0))
        .child(
            kui_ui::div(ui).w_full().mt(10.0).flex_col().gap(5.0)
                .child(
                    kui_ui::div(ui).w_full().h(64.0).py_pad(7.0).px_pad(10.0).rounded(8.0)
                        .bg(input_surface).border_1().border_color(if ctx_over { p.red.opacity(0.65) } else if ui.is_focused(ctx_eid) { p.focus } else { input_border })
                        .flex_row().items_start().child(ctx_el)
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                        .child(kui_ui::text_el(ui, if ctx_over { kui::tr(ui, "Personal context is over the 500-character limit.", "个人背景已超出 500 字上限。") } else { "" }).text_size(11.5).text_color(p.red_ink))
                        .child(kui_ui::text_el(ui, str(ctx_chars, " / 500")).text_size(11.5).font_mono().text_color(if ctx_over { p.red } else { p.faint }).whitespace_nowrap())
                )
        );

    // Password card
    let pw_sub = if st.draft.has_password {
        kui::tr(ui, "Password configured · sign in with password or email link", "已设置密码 · 可使用密码或邮件链接登录")
    } else {
        kui::tr(ui, "You sign in with a link sent to your email", "你当前通过发送到邮箱的验证链接登录")
    };
    var password_card = kui_ui::div(ui)
        .w_full().mt(20.0).rounded(12.0).bg(p.card).border_1().border_color(p.line).flex_col()
        .child(
            kui_ui::div(ui).min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0).flex_row().items_center().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Password", "密码")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, pw_sub).text_size(12.0).text_color(p.muted))
                )
                .child(pw_toggle_btn)
        );
    if st.password_open {
        var pw_save_wrap = kui_ui::div(ui).flex_none().child(pw_save_btn);
        if !pw_ready { pw_save_wrap = pw_save_wrap.opacity(0.45); }
        password_card = password_card.child(
            kui_ui::div(ui).w_full().py_pad(11.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line)
                .flex_row().items_center().justify_between().gap(12.0)
                .child(
                    kui_ui::div(ui).w(240.0).h(32.0).pl(10.0).pr(4.0).rounded(7.0)
                        .bg(input_surface).border_1().border_color(if ui.is_focused(pw_eid) { p.focus } else { input_border })
                        .flex_row().items_center().gap(4.0)
                        .child(pw_el)
                        .child(
                            kui_ui::div(ui).id_u64(reveal_pw_eid).role(kgpui::Role.Button).tab_index(0)
                                .size(24.0).rounded(5.0).hover_bg(p.hover).cursor_pointer()
                                .flex_row().items_center().justify_center()
                                .child(kui::pro_icon(ui, kui::ProIcon.Eye, 14.0, if st.password_revealed { p.ink } else { p.muted }))
                        )
                )
                .child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0).child(pw_cancel_btn).child(pw_save_wrap))
        );
    }

    let scroll_col = kui_ui::div(ui)
        .w_full().max_w(720.0).flex_col()
        .child(header_block)
        .child(note_banner)
        .child(profile_card)
        .child(time_section)
        .child(personal_ctx)
        .child(password_card);

    var page = kui_ui::div(ui)
        .relative().size_full().bg(p.panel).overflow_hidden()
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "scroll"))
                .size_full().overflow_y_scroll()
                .pt(22.0).pb(if dirty { 76.0 } else { 32.0 }).px_pad(if narrow { 18.0 } else { 28.0 })
                .flex_col().items_center()
                .child(scroll_col)
        );

    if dirty {
        var save_wrap = kui_ui::div(ui).flex_none().child(save_btn);
        if !can_save { save_wrap = save_wrap.opacity(0.45); }
        page = page.child(
            kui_ui::div(ui).absolute().bottom(14.0).left(0.0).right(0.0).flex_row().justify_center().px_pad(16.0)
                .child(
                    kui_ui::div(ui).h(42.0).pl(14.0).pr(8.0).rounded(11.0).bg(p.card).border_1().border_color(p.line_strong).shadow_lg()
                        .flex_row().items_center().gap(12.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Unsaved changes", "有未保存的更改")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(discard_btn).child(save_wrap))
                )
        );
    }

    if st.toast_kind != 0 {
        let tmsg = if st.toast_kind == 1 { kui::tr(ui, "Profile saved", "个人资料已保存") }
            else if st.toast_kind == 2 { kui::tr(ui, "Profile picture updated", "头像已更新") }
            else if st.toast_kind == 3 { kui::tr(ui, "Profile picture removed", "已移除头像") }
            else if st.toast_kind == 4 { kui::tr(ui, "Role updated", "职位角色已更新") }
            else if st.toast_kind == 5 { kui::tr(ui, "Timezone updated", "时区已更新") }
            else if st.toast_kind == 6 { kui::tr(ui, "Week start updated", "每周起始日已更新") }
            else if st.toast_kind == 7 { kui::tr(ui, "Password updated", "密码已更新") }
            else { kui::tr(ui, "Profile details sync across every workspace you belong to.", "个人资料会自动同步至你加入的所有工作区。") };
        page = page.child(
            kui_ui::div(ui).absolute().top(12.0).right(14.0)
                .child(kui::pro_toast_banner(ui, tmsg, if st.toast_kind == 8 { p.blue } else { p.green }))
        );
    }

    let navs = settings_nav_items(ui);
    let shell, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), st.workspace, navs, st.active_nav, st.sidebar_open, page, false);
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:settings-profile");
    let sid2 = kui_ui::eid_child(sid, "meta");
    let s_fn_s = kui_ui::eid_child(sid, "sfn");
    let s_ln_s = kui_ui::eid_child(sid, "sln");
    let s_em_s = kui_ui::eid_child(sid, "sem");
    let s_cx_s = kui_ui::eid_child(sid, "scx");
    let s_fn_d = kui_ui::eid_child(sid, "dfn");
    let s_ln_d = kui_ui::eid_child(sid, "dln");
    let s_em_d = kui_ui::eid_child(sid, "dem");
    let s_cx_d = kui_ui::eid_child(sid, "dcx");
    let s_pw_d = kui_ui::eid_child(sid, "dpw");

    var b1: i64 = 0;
    var b2: i64 = 0;
    var side_closed = false;
    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0; // role_idx+1 = 0 => -1
        }
        b1 = r.int_val;
        side_closed = r.bool_val;
    }
    {
        let r2 .= ui.state_of(sid2);
        b2 = r2.int_val;
    }

    let role_idx = (b1 & 15) - 1;
    let tz_idx = (b1 >> 4) & 7;
    let wk = week_from_int((b1 >> 7) & 3);
    let av = (b1 >> 9) & 7;
    let has_pw = ((b1 >> 12) & 1) != 0;
    let av_cyc = (b1 >> 13) & 7;

    let om_v = b2 & 3;
    let open_menu = if om_v == 1 { OpenMenu.Role } else if om_v == 2 { OpenMenu.Timezone } else if om_v == 3 { OpenMenu.WeekStart } else { OpenMenu.None };

    var st = State {
        id_str: "settings-profile",
        workspace: "Acme",
        saved: ProfileValues {
            first_name: ui.read_text_state(s_fn_s, "Alex"),
            last_name: ui.read_text_state(s_ln_s, "Morgan"),
            email: ui.read_text_state(s_em_s, "alex@acme.com"),
            role_idx: role_idx,
            tz_idx: tz_idx,
            week_start: wk,
            context: ui.read_text_state(s_cx_s, ""),
            avatar_preset: av,
            has_password: has_pw,
        },
        draft: ProfileValues {
            first_name: ui.read_text_state(s_fn_d, "Alex"),
            last_name: ui.read_text_state(s_ln_d, "Morgan"),
            email: ui.read_text_state(s_em_d, "alex@acme.com"),
            role_idx: role_idx,
            tz_idx: tz_idx,
            week_start: wk,
            context: ui.read_text_state(s_cx_d, ""),
            avatar_preset: av,
            has_password: has_pw,
        },
        avatar_cycle: av_cyc,
        open_menu: open_menu,
        email_editing: ((b2 >> 2) & 1) != 0,
        password_open: ((b2 >> 3) & 1) != 0,
        password_draft: ui.read_text_state(s_pw_d, ""),
        password_revealed: ((b2 >> 4) & 1) != 0,
        toast_kind: (b2 >> 5) & 15,
        active_nav: 0,
        sidebar_open: !side_closed,
    };

    let el = st.render(ui);

    ui.write_text_state(s_fn_s, st.saved.first_name);
    ui.write_text_state(s_ln_s, st.saved.last_name);
    ui.write_text_state(s_em_s, st.saved.email);
    ui.write_text_state(s_cx_s, st.saved.context);
    ui.write_text_state(s_fn_d, st.draft.first_name);
    ui.write_text_state(s_ln_d, st.draft.last_name);
    ui.write_text_state(s_em_d, st.draft.email);
    ui.write_text_state(s_cx_d, st.draft.context);
    ui.write_text_state(s_pw_d, st.password_draft);

    let new_om = match st.open_menu { None => 0, Role => 1, Timezone => 2, WeekStart => 3 };
    {
        let rw .= ui.state_of(sid);
        rw.int_val = ((st.saved.role_idx + 1) & 15)
            | ((st.saved.tz_idx & 7) << 4)
            | ((week_to_int(st.saved.week_start) & 3) << 7)
            | ((st.saved.avatar_preset & 7) << 9)
            | (if st.saved.has_password { 1 << 12 } else { 0 })
            | ((st.avatar_cycle & 7) << 13);
        rw.bool_val = !st.sidebar_open;
    }
    {
        let rw2 .= ui.state_of(sid2);
        rw2.int_val = (new_om & 3)
            | (if st.email_editing { 1 << 2 } else { 0 })
            | (if st.password_open { 1 << 3 } else { 0 })
            | (if st.password_revealed { 1 << 4 } else { 0 })
            | ((st.toast_kind & 15) << 5);
    }
    el
}
