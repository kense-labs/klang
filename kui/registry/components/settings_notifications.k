// SettingsNotifications — Personal notification preferences with daily digest, send-time picker,
// weekly usage report, per-event delivery channel filters/comboboxes, bulk "Notify on" menu,
// and overnight quiet hours inside AppShell.
// Source-to-source pure-K port of KUI registry/src/components/settings_notifications.rs.

namespace kui_settings_notifications;

import std;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;
import components.app_shell;

let SUN_SVG: const u8[:] = "<path d=\"M17 12C17 14.7614 14.7614 17 12 17C9.23858 17 7 14.7614 7 12C7 9.23858 9.23858 7 12 7C14.7614 7 17 9.23858 17 12Z\" stroke=\"currentColor\" stroke-width=\"1.9\"/><path d=\"M12 2V3.5M12 20.5V22M19.0708 19.0713L18.0101 18.0106M5.98926 5.98926L4.9286 4.9286M22 12H20.5M3.5 12H2M19.0713 4.92871L18.0106 5.98937M5.98975 18.0107L4.92909 19.0714\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-width=\"1.9\"/>";
let MOON_SVG: const u8[:] = "<path d=\"M20.5 14.469C19.3635 15.0768 18.0654 15.4199 16.687 15.4199C12.2097 15.4199 8.58014 11.7903 8.58014 7.31299C8.58014 5.9346 8.92324 4.63647 9.53101 3.5C5.76818 4.56898 3 8.03198 3 12.1429C3 17.0345 6.96548 21 11.8571 21C15.968 21 19.431 18.2318 20.5 14.469Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let MOBILE_SVG: const u8[:] = "<path d=\"M13.5 2H10.5C8.14298 2 6.96447 2 6.23223 2.73223C5.5 3.46447 5.5 4.64298 5.5 7V17C5.5 19.357 5.5 20.5355 6.23223 21.2678C6.96447 22 8.14298 22 10.5 22H13.5C15.857 22 17.0355 22 17.7678 21.2678C18.5 20.5355 18.5 19.357 18.5 17V7C18.5 4.64298 18.5 3.46447 17.7678 2.73223C17.0355 2 15.857 2 13.5 2Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.125 19H12M12.25 19C12.25 19.1381 12.1381 19.25 12 19.25C11.8619 19.25 11.75 19.1381 11.75 19C11.75 18.8619 11.8619 18.75 12 18.75C12.1381 18.75 12.25 18.8619 12.25 19Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let CHECK_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.1\"/>";

enum NotificationChannel { Both, Email, Mobile, Inbox }
enum ChannelFilter { All, Email, Mobile, Inbox }

struct NotificationTypePref {
    id: const u8[:],
    title_en: const u8[:],
    title_zh: const u8[:],
    note_en: const u8[:],
    note_zh: const u8[:],
    channel: NotificationChannel,
}

struct QuietHours {
    enabled: bool = false,
    from_idx: i64 = 2, // 22:00
    to_idx: i64 = 2,   // 08:00
}

struct NotificationValues {
    digest_enabled: bool = true,
    digest_time_idx: i64 = 1, // 08:00
    timezone: const u8[:] = "Europe/Vienna",
    weekly_report: bool = false,
    channels_packed: i64 = 0, // 8 types x 2 bits
    quiet_hours: QuietHours = QuietHours {},
}

struct SettingsNotificationsUser {
    name: const u8[:] = "Alex Morgan",
    email: const u8[:] = "alex@acme.com",
}

struct State {
    id_str: const u8[:],
    workspace: const u8[:] = "Acme",
    user: SettingsNotificationsUser = SettingsNotificationsUser {},
    values: NotificationValues = NotificationValues {},
    channel_filter: i64 = 0, // 0=All, 1=Email, 2=Mobile, 3=Inbox
    open_menu: i64 = 0,      // 0=None, 1=DigestTime, 2=NotifyAll, 3=QuietFrom, 4=QuietTo, 10..17=TypeChannel(0..7)
    toast_code: i64 = 0,
    active_nav: i64 = 2,
    sidebar_open: bool = true,
}

fn default_channels_packed() -> i64 {
    // 0=Both, 1=Email, 2=Mobile, 3=Inbox
    // 0:mentions=Both(0), 1:replies=Both(0), 2:approvals=Both(0), 3:finished=Mobile(2),
    // 4:failed=Both(0), 5:shared=Email(1), 6:access=Email(1), 7:usage=Email(1)
    (2 << 6) | (1 << 10) | (1 << 12) | (1 << 14)
}

fn new(id: const u8[:] = "settings-notifications") -> State {
    State {
        id_str: id,
        values: NotificationValues {
            digest_enabled: true,
            digest_time_idx: 1,
            timezone: "Europe/Vienna",
            weekly_report: false,
            channels_packed: default_channels_packed(),
            quiet_hours: QuietHours { enabled: false, from_idx: 2, to_idx: 2 },
        },
        ..
    }
}

fn ch_from_i64(v: i64) -> NotificationChannel {
    if v == 1 { NotificationChannel.Email }
    else if v == 2 { NotificationChannel.Mobile }
    else if v == 3 { NotificationChannel.Inbox }
    else { NotificationChannel.Both }
}

fn ch_to_i64(c: NotificationChannel) -> i64 {
    match c {
        Both => 0,
        Email => 1,
        Mobile => 2,
        Inbox => 3,
    }
}

fn ch_label_tr(ui: const kui_ui::Ui&, c: NotificationChannel) -> const u8[:] {
    match c {
        Both => kui::tr(ui, "Email and mobile", "邮件与移动端"),
        Email => kui::tr(ui, "Email", "邮件"),
        Mobile => kui::tr(ui, "Mobile", "移动端"),
        Inbox => kui::tr(ui, "Inbox only", "仅收件箱"),
    }
}

fn ch_desc_tr(ui: const kui_ui::Ui&, c: NotificationChannel) -> const u8[:] {
    match c {
        Both => kui::tr(ui, "Email and mobile push", "邮件与移动推送"),
        Email => kui::tr(ui, "Email only, plus inbox", "仅发邮件并保留收件箱"),
        Mobile => kui::tr(ui, "Push alert only, plus inbox", "仅移动推送并保留收件箱"),
        Inbox => kui::tr(ui, "Silent in your inbox", "静默保存在收件箱"),
    }
}

fn render_ch_icon(ui: kui_ui::Ui&, c: NotificationChannel, side: f32, col: kgpui::Hsla) -> kui_ui::El {
    match c {
        Both => kui::pro_icon(ui, kui::ProIcon.Bell, side, col),
        Email => kui::pro_icon(ui, kui::ProIcon.Mail, side, col),
        Mobile => kui::pro_svg(ui, MOBILE_SVG, side, 24.0, col),
        Inbox => kui::pro_icon(ui, kui::ProIcon.Inbox, side, col),
    }
}

fn filter_label_tr(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 1 { kui::tr(ui, "Email", "邮件") }
    else if idx == 2 { kui::tr(ui, "Mobile", "移动端") }
    else if idx == 3 { kui::tr(ui, "Inbox only", "仅收件箱") }
    else { kui::tr(ui, "All", "全部") }
}

fn filter_matches(filt: i64, ch: NotificationChannel) -> bool {
    if filt == 0 { return true; }
    if filt == 1 {
        return match ch {
            Both => true,
            Email => true,
            _ => false,
        };
    }
    if filt == 2 {
        return match ch {
            Both => true,
            Mobile => true,
            _ => false,
        };
    }
    match ch {
        Inbox => true,
        _ => false,
    }
}

fn digest_time_str(idx: i64) -> const u8[:] {
    if idx == 0 { "07:00" }
    else if idx == 1 { "08:00" }
    else if idx == 2 { "09:00" }
    else if idx == 3 { "10:00" }
    else if idx == 4 { "12:00" }
    else if idx == 5 { "17:00" }
    else { "18:00" }
}

fn digest_time_is_night(idx: i64) -> bool { idx >= 6 }

fn quiet_from_str(idx: i64) -> const u8[:] {
    if idx == 0 { "20:00" }
    else if idx == 1 { "21:00" }
    else if idx == 2 { "22:00" }
    else if idx == 3 { "23:00" }
    else { "00:00" }
}

fn quiet_to_str(idx: i64) -> const u8[:] {
    if idx == 0 { "06:00" }
    else if idx == 1 { "07:00" }
    else if idx == 2 { "08:00" }
    else if idx == 3 { "09:00" }
    else { "10:00" }
}

fn render_time_glyph(ui: kui_ui::Ui&, is_night: bool, side: f32, col: kgpui::Hsla) -> kui_ui::El {
    if is_night {
        kui::pro_svg(ui, MOON_SVG, side, 24.0, col)
    } else {
        kui::pro_svg(ui, SUN_SVG, side, 24.0, col)
    }
}

fn get_type_channel(packed: i64, idx: i64) -> NotificationChannel {
    ch_from_i64((packed >> (idx * 2)) & 3)
}

fn set_type_channel(packed: i64, idx: i64, ch: NotificationChannel) -> i64 {
    let shift = idx * 2;
    let mask = ~(3 << shift);
    (packed & mask) | (ch_to_i64(ch) << shift)
}

fn set_all_channels_packed(ch: NotificationChannel) -> i64 {
    var p: i64 = 0;
    let v = ch_to_i64(ch);
    var i: i64 = 0;
    while i < 8 {
        p = p | (v << (i * 2));
        i += 1;
    }
    p
}

fn type_pref(idx: i64, packed: i64) -> NotificationTypePref {
    let ch = get_type_channel(packed, idx);
    if idx == 0 {
        NotificationTypePref { id: "mentions", title_en: "Mentions", title_zh: "提及我的", note_en: "Someone mentions you in a chat or a file", note_zh: "有人在对话或文件中提及你", channel: ch }
    } else if idx == 1 {
        NotificationTypePref { id: "replies", title_en: "Replies", title_zh: "评论回复", note_en: "Answers to your comments", note_zh: "针对你评论的回复", channel: ch }
    } else if idx == 2 {
        NotificationTypePref { id: "approvals", title_en: "Approvals", title_zh: "待审批操作", note_en: "An agent waits for your OK before it acts", note_zh: "智能体执行敏感动作前等待你的批准", channel: ch }
    } else if idx == 3 {
        NotificationTypePref { id: "finished-runs", title_en: "Finished runs", title_zh: "运行已完成", note_en: "An agent you started is done", note_zh: "你启动的智能体任务已完成", channel: ch }
    } else if idx == 4 {
        NotificationTypePref { id: "failed-runs", title_en: "Failed runs", title_zh: "运行失败", note_en: "A run stopped with an error or ran out of budget", note_zh: "任务因错误中止或超出预算上限", channel: ch }
    } else if idx == 5 {
        NotificationTypePref { id: "shared", title_en: "Shared with you", title_zh: "与我共享", note_en: "Chats, folders and agents others share", note_zh: "他人分享给你的对话、文件夹与智能体", channel: ch }
    } else if idx == 6 {
        NotificationTypePref { id: "access-requests", title_en: "Access requests", title_zh: "访问权限申请", note_en: "People asking to join a folder or agent you own", note_zh: "成员请求加入你拥有的文件夹或智能体", channel: ch }
    } else {
        NotificationTypePref { id: "usage-limits", title_en: "Usage limits", title_zh: "用量阈值提醒", note_en: "Your plan reaches 80% and 100% of its credits", note_zh: "套餐额度达到 80% 与 100% 时提醒", channel: ch }
    }
}

fn toast_msg(ui: const kui_ui::Ui&, code: i64) -> const u8[:] {
    if code == 1 { kui::tr(ui, "Daily digest turned on", "已开启每日摘要") }
    else if code == 2 { kui::tr(ui, "Daily digest turned off", "已关闭每日摘要") }
    else if code == 3 { kui::tr(ui, "Digest time updated", "摘要发送时间已更新") }
    else if code == 4 { kui::tr(ui, "Weekly usage report enabled", "已开启每周用量报告") }
    else if code == 5 { kui::tr(ui, "Weekly usage report disabled", "已关闭每周用量报告") }
    else if code == 6 { kui::tr(ui, "Notification channel updated", "通知渠道已更新") }
    else if code == 7 { kui::tr(ui, "All types set to: Email and mobile", "全部通知已设为：邮件与移动端") }
    else if code == 8 { kui::tr(ui, "All types set to: Email", "全部通知已设为：邮件") }
    else if code == 9 { kui::tr(ui, "All types set to: Mobile", "全部通知已设为：移动端") }
    else if code == 10 { kui::tr(ui, "All types set to: Inbox only", "全部通知已设为：仅收件箱") }
    else if code == 11 { kui::tr(ui, "Quiet hours enabled", "夜间免打扰已开启") }
    else if code == 12 { kui::tr(ui, "Quiet hours disabled", "夜间免打扰已关闭") }
    else if code == 13 { kui::tr(ui, "Quiet hours updated", "免打扰时段已更新") }
    else { "" }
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

fn render_combobox_trigger(
    ui: kui_ui::Ui&,
    eid: u64,
    lead_icon: kui_ui::El,
    value_text: const u8[:],
    width: f32,
    is_open: bool,
    input_surface: kgpui::Hsla,
    input_border: kgpui::Hsla,
    p: kui::ProPalette,
) -> kui_ui::El, bool {
    let clicked = ui.was_clicked(eid);
    let border_c = if is_open { p.line_strong } else { input_border };
    let chev = if is_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown };
    let el = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.ComboBox)
        .tab_index(0)
        .flex_none()
        .w(width)
        .h(32.0)
        .pl(10.0)
        .pr(8.0)
        .rounded(7.0)
        .bg(input_surface)
        .hover_bg(p.hover)
        .border_1()
        .border_color(border_c)
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .child(lead_icon)
        .child(
            kui_ui::text_el(ui, value_text)
                .flex_1()
                .min_w(0.0)
                .truncate()
                .text_size(13.0)
                .text_color(p.ink)
                .whitespace_nowrap(),
        )
        .child(kui::pro_icon(ui, chev, 14.0, p.muted));
    return el, clicked;
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let root_id = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 860.0;
    let input_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let input_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };
    let menu_bg = if p.dark { kui_ui::rgb(0x1f1f22) } else { kui_ui::rgb(0xffffff) };
    let seg_track_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.04) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.035) };
    let seg_pill_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.11) } else { kui_ui::rgb(0xffffff) };

    var page = kui_ui::div(ui)
        .w_full()
        .max_w(760.0)
        .flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Notifications", "通知")).text_size(24.0).font_medium().text_color(p.strong))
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
            .text_color(p.text),
        );

    // ── 1. Digest section ────────────────────────────────────────────────────────
    let digest_sw, digest_toggled = kui::pro_switch(
        ui,
        str(st.id_str, "-digest-sw"),
        st.values.digest_enabled,
        kui::tr(ui, "Daily digest", "每日摘要"),
    );
    if digest_toggled {
        st.open_menu = 0;
        st.toast_code = if st.values.digest_enabled { 1 } else { 2 };
    }

    var digest_card = kui_ui::div(ui)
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
                .pl(16.0)
                .pr(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(20.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Daily digest", "每日摘要")).text_size(13.0).font_medium().text_color(p.strong))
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
                            .text_color(p.muted),
                        ),
                )
                .child(digest_sw),
        );

    if st.values.digest_enabled {
        let dt_eid = kui_ui::eid_child(root_id, "digest-time");
        let dt_open = st.open_menu == 1;
        let dt_trigger, dt_clicked = render_combobox_trigger(
            ui,
            dt_eid,
            render_time_glyph(ui, digest_time_is_night(st.values.digest_time_idx), 15.0, p.muted),
            digest_time_str(st.values.digest_time_idx),
            112.0,
            dt_open,
            input_surface,
            input_border,
            p,
        );
        if dt_clicked {
            st.open_menu = if dt_open { 0 } else { 1 };
        }

        digest_card = digest_card.child(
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
                .gap(20.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Send at", "发送时间")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(
                            kui_ui::text_el(ui, str(kui::tr(ui, "In your time zone, ", "按你的时区发送，"), st.values.timezone))
                                .text_size(12.0)
                                .text_color(p.muted),
                        ),
                )
                .child(dt_trigger),
        );

        if st.open_menu == 1 {
            var opts_row = kui_ui::div(ui)
                .px_pad(16.0)
                .py_pad(8.0)
                .border_t_1()
                .border_color(p.line)
                .bg(menu_bg)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0);
            var ti: i64 = 0;
            while ti < 7 {
                let opt_id = kui_ui::eid_index(kui_ui::eid_child(root_id, "dt-opt"), ti);
                if ui.was_clicked(opt_id) {
                    st.values.digest_time_idx = ti;
                    st.open_menu = 0;
                    st.toast_code = 3;
                }
                let sel = st.values.digest_time_idx == ti;
                var opt_el = kui_ui::div(ui)
                    .id_u64(opt_id)
                    .role(kgpui::Role.ListBoxOption)
                    .tab_index(0)
                    .h(28.0)
                    .px_pad(10.0)
                    .rounded(7.0)
                    .bg(if sel { p.hover } else { kgpui::transparent_black() })
                    .hover_bg(p.hover)
                    .border_1()
                    .border_color(if sel { p.line_strong } else { p.line })
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(render_time_glyph(ui, digest_time_is_night(ti), 14.0, p.muted))
                    .child(
                        kui_ui::text_el(ui, digest_time_str(ti))
                            .text_size(12.0)
                            .text_color(if sel { p.ink } else { p.text })
                            .whitespace_nowrap(),
                    );
                if sel {
                    opt_el = opt_el.child(kui::pro_svg(ui, CHECK_SVG, 13.0, 24.0, p.ink));
                }
                opts_row = opts_row.child(opt_el);
                ti += 1;
            }
            digest_card = digest_card.child(opts_row);
        }
    }

    let weekly_sw, weekly_toggled = kui::pro_switch(
        ui,
        str(st.id_str, "-weekly-sw"),
        st.values.weekly_report,
        kui::tr(ui, "Weekly usage report", "每周用量报告"),
    );
    if weekly_toggled {
        st.toast_code = if st.values.weekly_report { 4 } else { 5 };
    }

    digest_card = digest_card.child(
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
            .gap(20.0)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(2.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Weekly usage report", "每周用量报告")).text_size(13.0).font_medium().text_color(p.strong))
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
                        .text_color(p.muted),
                    ),
            )
            .child(weekly_sw),
    );

    page = page.child(
        kui_ui::div(ui)
            .mt(28.0)
            .flex_col()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Digest", "邮件摘要")).text_size(14.0).font_medium().text_color(p.strong))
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
                .text_color(p.muted),
            )
            .child(digest_card),
    );

    // ── 2. Notification types section ────────────────────────────────────────────
    var filter_bar = kui_ui::div(ui)
        .h(32.0)
        .p(3.0)
        .rounded(8.0)
        .bg(seg_track_bg)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0);

    var fi: i64 = 0;
    while fi < 4 {
        let f_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "notif-filt"), fi);
        if ui.was_clicked(f_eid) {
            st.channel_filter = fi;
            st.open_menu = 0;
        }
        let sel = st.channel_filter == fi;
        var cnt: i64 = 0;
        var ti: i64 = 0;
        while ti < 8 {
            if filter_matches(fi, get_type_channel(st.values.channels_packed, ti)) {
                cnt += 1;
            }
            ti += 1;
        }
        var tab = kui_ui::div(ui)
            .id_u64(f_eid)
            .role(kgpui::Role.Tab)
            .tab_index(0)
            .h_full()
            .px_pad(10.0)
            .rounded(6.0)
            .bg(if sel { seg_pill_bg } else { kgpui::transparent_black() })
            .hover_bg(if sel { seg_pill_bg } else { p.hover })
            .flex_row()
            .items_center()
            .cursor_pointer()
            .child(
                kui_ui::text_el(ui, str(filter_label_tr(ui, fi), " (", cnt, ")"))
                    .text_size(12.0)
                    .text_color(if sel { p.ink } else { p.muted })
                    .whitespace_nowrap(),
            );
        if sel {
            tab = tab.border_1().border_color(p.line);
        }
        filter_bar = filter_bar.child(tab);
        fi += 1;
    }

    let all_open = st.open_menu == 2;
    let all_eid = kui_ui::eid_child(root_id, "notify-all-btn");
    if ui.was_clicked(all_eid) {
        st.open_menu = if all_open { 0 } else { 2 };
    }
    let all_btn = kui_ui::div(ui)
        .id_u64(all_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .flex_none()
        .w(176.0)
        .h(28.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(if all_open { p.hover } else { kgpui::transparent_black() })
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .gap(4.0)
        .cursor_pointer()
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Notify on", "通知渠道"))
                .text_size(12.0)
                .text_color(if all_open { p.ink } else { p.muted })
                .whitespace_nowrap(),
        )
        .child(kui::pro_icon(
            ui,
            if all_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown },
            13.0,
            if all_open { p.ink } else { p.muted },
        ));

    var types_card = kui_ui::div(ui)
        .mt(10.0)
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
                .gap(20.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Notify me about", "通知事件")).text_size(12.0).text_color(p.muted))
                .child(all_btn),
        );

    if st.open_menu == 2 {
        var bulk_box = kui_ui::div(ui)
            .px_pad(12.0)
            .py_pad(8.0)
            .border_t_1()
            .border_color(p.line)
            .bg(menu_bg)
            .flex_col()
            .gap(4.0)
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Set every type to", "将全部通知设为"))
                    .px_pad(6.0)
                    .pb(2.0)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(p.faint),
            );
        var ci: i64 = 0;
        while ci < 4 {
            let ch = ch_from_i64(ci);
            let opt_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "bulk-ch"), ci);
            if ui.was_clicked(opt_eid) {
                st.values.channels_packed = set_all_channels_packed(ch);
                st.open_menu = 0;
                st.toast_code = 7 + ci;
            }
            let all_match = st.values.channels_packed == set_all_channels_packed(ch);
            var item_row = kui_ui::div(ui)
                .id_u64(opt_eid)
                .role(kgpui::Role.MenuItem)
                .tab_index(0)
                .min_h(40.0)
                .px_pad(10.0)
                .py_pad(6.0)
                .rounded(7.0)
                .bg(if all_match { p.hover } else { kgpui::transparent_black() })
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(10.0)
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(render_ch_icon(ui, ch, 15.0, p.muted))
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .gap(1.0)
                                .child(kui_ui::text_el(ui, ch_label_tr(ui, ch)).text_size(13.0).text_color(if all_match { p.ink } else { p.text }))
                                .child(kui_ui::text_el(ui, ch_desc_tr(ui, ch)).text_size(12.0).text_color(p.faint)),
                        ),
                );
            if all_match {
                item_row = item_row.child(kui::pro_svg(ui, CHECK_SVG, 14.0, 24.0, p.ink));
            }
            bulk_box = bulk_box.child(item_row);
            ci += 1;
        }
        types_card = types_card.child(bulk_box);
    }

    var matched: i64 = 0;
    var idx: i64 = 0;
    while idx < 8 {
        let item = type_pref(idx, st.values.channels_packed);
        if filter_matches(st.channel_filter, item.channel) {
            matched += 1;
            let row_menu_id = 10 + idx;
            let is_open = st.open_menu == row_menu_id;
            let trig_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "type-ch"), idx);
            let trig_el, trig_clicked = render_combobox_trigger(
                ui,
                trig_eid,
                render_ch_icon(ui, item.channel, 15.0, p.muted),
                ch_label_tr(ui, item.channel),
                176.0,
                is_open,
                input_surface,
                input_border,
                p,
            );
            if trig_clicked {
                st.open_menu = if is_open { 0 } else { row_menu_id };
            }

            types_card = types_card.child(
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
                    .gap(20.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .flex_col()
                            .gap(2.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, item.title_en, item.title_zh)).text_size(13.0).font_medium().text_color(p.strong))
                            .child(kui_ui::text_el(ui, kui::tr(ui, item.note_en, item.note_zh)).text_size(12.0).text_color(p.muted)),
                    )
                    .child(trig_el),
            );

            if st.open_menu == row_menu_id {
                var ch_opts = kui_ui::div(ui)
                    .px_pad(16.0)
                    .py_pad(8.0)
                    .border_t_1()
                    .border_color(p.line)
                    .bg(menu_bg)
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .gap(6.0);
                var ci: i64 = 0;
                while ci < 4 {
                    let ch = ch_from_i64(ci);
                    let opt_eid = kui_ui::eid_index(
                        kui_ui::eid_index(kui_ui::eid_child(root_id, "type-opt"), idx),
                        ci,
                    );
                    if ui.was_clicked(opt_eid) {
                        st.values.channels_packed = set_type_channel(st.values.channels_packed, idx, ch);
                        st.open_menu = 0;
                        st.toast_code = 6;
                    }
                    let sel = ch_to_i64(item.channel) == ci;
                    var opt_el = kui_ui::div(ui)
                        .id_u64(opt_eid)
                        .role(kgpui::Role.ListBoxOption)
                        .tab_index(0)
                        .h(28.0)
                        .px_pad(10.0)
                        .rounded(7.0)
                        .bg(if sel { p.hover } else { kgpui::transparent_black() })
                        .hover_bg(p.hover)
                        .border_1()
                        .border_color(if sel { p.line_strong } else { p.line })
                        .flex_row()
                        .items_center()
                        .gap(6.0)
                        .cursor_pointer()
                        .child(render_ch_icon(ui, ch, 14.0, p.muted))
                        .child(
                            kui_ui::text_el(ui, ch_label_tr(ui, ch))
                                .text_size(12.0)
                                .text_color(if sel { p.ink } else { p.text })
                                .whitespace_nowrap(),
                        );
                    if sel {
                        opt_el = opt_el.child(kui::pro_svg(ui, CHECK_SVG, 13.0, 24.0, p.ink));
                    }
                    ch_opts = ch_opts.child(opt_el);
                    ci += 1;
                }
                types_card = types_card.child(ch_opts);
            }
        }
        idx += 1;
    }

    if matched == 0 {
        let reset_eid = kui_ui::eid_child(root_id, "notif-filter-reset");
        if ui.was_clicked(reset_eid) {
            st.channel_filter = 0;
        }
        types_card = types_card.child(
            kui_ui::div(ui)
                .py_pad(28.0)
                .px_pad(16.0)
                .border_t_1()
                .border_color(p.line)
                .flex_col()
                .items_center()
                .gap(8.0)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "No notification types use this channel.", "当前没有使用此渠道的通知类型。"))
                        .text_size(13.0)
                        .text_color(p.muted),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(reset_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .px_pad(10.0)
                        .h(26.0)
                        .rounded(6.0)
                        .bg(p.chip)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Show all", "显示全部")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap()),
                ),
        );
    }

    page = page.child(
        kui_ui::div(ui)
            .mt(28.0)
            .flex_col()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Notification types", "通知类型")).text_size(14.0).font_medium().text_color(p.strong))
            .child(kui_ui::text_el(ui, kui::tr(ui, "Choose where each one is delivered.", "为每种事件选择投递渠道。")).mt(2.0).text_size(13.0).text_color(p.muted))
            .child(kui_ui::div(ui).mt(12.0).flex_row().items_center().child(filter_bar))
            .child(types_card),
    );

    // ── 3. Quiet hours section ───────────────────────────────────────────────────
    let quiet_sw, quiet_toggled = kui::pro_switch(
        ui,
        str(st.id_str, "-quiet-sw"),
        st.values.quiet_hours.enabled,
        kui::tr(ui, "Hold pushes at night", "夜间暂缓推送"),
    );
    if quiet_toggled {
        st.open_menu = 0;
        st.toast_code = if st.values.quiet_hours.enabled { 11 } else { 12 };
    }

    var quiet_card = kui_ui::div(ui)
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
                .pl(16.0)
                .pr(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(20.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Hold pushes at night", "夜间暂缓推送")).text_size(13.0).font_medium().text_color(p.strong))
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
                            .text_color(p.muted),
                        ),
                )
                .child(quiet_sw),
        );

    if st.values.quiet_hours.enabled {
        let qf_eid = kui_ui::eid_child(root_id, "quiet-from");
        let qt_eid = kui_ui::eid_child(root_id, "quiet-to");
        let qf_open = st.open_menu == 3;
        let qt_open = st.open_menu == 4;

        let qf_trig, qf_clicked = render_combobox_trigger(
            ui,
            qf_eid,
            render_time_glyph(ui, true, 15.0, p.muted),
            quiet_from_str(st.values.quiet_hours.from_idx),
            104.0,
            qf_open,
            input_surface,
            input_border,
            p,
        );
        if qf_clicked {
            st.open_menu = if qf_open { 0 } else { 3 };
        }

        let qt_trig, qt_clicked = render_combobox_trigger(
            ui,
            qt_eid,
            render_time_glyph(ui, false, 15.0, p.muted),
            quiet_to_str(st.values.quiet_hours.to_idx),
            104.0,
            qt_open,
            input_surface,
            input_border,
            p,
        );
        if qt_clicked {
            st.open_menu = if qt_open { 0 } else { 4 };
        }

        quiet_card = quiet_card.child(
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
                .gap(20.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Schedule", "免打扰窗口")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(
                            kui_ui::text_el(ui, str(kui::tr(ui, "In your time zone, ", "按你的时区执行，"), st.values.timezone))
                                .text_size(12.0)
                                .text_color(p.muted),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(qf_trig)
                        .child(kui_ui::text_el(ui, "–").text_size(13.0).text_color(p.faint))
                        .child(qt_trig),
                ),
        );

        if st.open_menu == 3 || st.open_menu == 4 {
            let is_from = st.open_menu == 3;
            var q_opts = kui_ui::div(ui)
                .px_pad(16.0)
                .py_pad(8.0)
                .border_t_1()
                .border_color(p.line)
                .bg(menu_bg)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(6.0);
            var qi: i64 = 0;
            while qi < 5 {
                let opt_id = kui_ui::eid_index(
                    kui_ui::eid_child(root_id, if is_from { "qf-opt" } else { "qt-opt" }),
                    qi,
                );
                if ui.was_clicked(opt_id) {
                    if is_from {
                        st.values.quiet_hours.from_idx = qi;
                    } else {
                        st.values.quiet_hours.to_idx = qi;
                    }
                    st.open_menu = 0;
                    st.toast_code = 13;
                }
                let sel = if is_from { st.values.quiet_hours.from_idx == qi } else { st.values.quiet_hours.to_idx == qi };
                let label_s = if is_from { quiet_from_str(qi) } else { quiet_to_str(qi) };
                var opt_el = kui_ui::div(ui)
                    .id_u64(opt_id)
                    .role(kgpui::Role.ListBoxOption)
                    .tab_index(0)
                    .h(28.0)
                    .px_pad(10.0)
                    .rounded(7.0)
                    .bg(if sel { p.hover } else { kgpui::transparent_black() })
                    .hover_bg(p.hover)
                    .border_1()
                    .border_color(if sel { p.line_strong } else { p.line })
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(render_time_glyph(ui, is_from, 14.0, p.muted))
                    .child(
                        kui_ui::text_el(ui, label_s)
                            .text_size(12.0)
                            .text_color(if sel { p.ink } else { p.text })
                            .whitespace_nowrap(),
                    );
                if sel {
                    opt_el = opt_el.child(kui::pro_svg(ui, CHECK_SVG, 13.0, 24.0, p.ink));
                }
                q_opts = q_opts.child(opt_el);
                qi += 1;
            }
            quiet_card = quiet_card.child(q_opts);
        }
    }

    page = page.child(
        kui_ui::div(ui)
            .mt(28.0)
            .flex_col()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Quiet hours", "免打扰时段")).text_size(14.0).font_medium().text_color(p.strong))
            .child(quiet_card),
    );

    var outer = kui_ui::div(ui)
        .relative()
        .size_full()
        .bg(p.panel)
        .overflow_hidden()
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(root_id, "scroll"))
                .size_full()
                .overflow_y_scroll()
                .pt(24.0)
                .pb(44.0)
                .px_pad(if narrow { 18.0 } else { 28.0 })
                .flex_col()
                .items_center()
                .child(page),
        );

    if st.toast_code > 0 {
        outer = outer.child(
            kui_ui::div(ui)
                .absolute()
                .top(12.0)
                .right(14.0)
                .child(kui::pro_toast_banner(ui, toast_msg(ui, st.toast_code), p.green)),
        );
    }

    let navs = settings_nav_items(ui);
    let shell, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), st.workspace, navs, st.active_nav, st.sidebar_open, outer, false);
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:settings-notifications");
    let sid2 = kui_ui::eid_child(sid, "s2");
    var st = new("settings-notifications");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.values.channels_packed = r.int_val & 0xFFFF;
            st.values.digest_enabled = ((r.int_val >> 16) & 1) != 0;
            st.values.weekly_report = ((r.int_val >> 17) & 1) != 0;
            st.values.quiet_hours.enabled = ((r.int_val >> 18) & 1) != 0;
            st.values.digest_time_idx = (r.int_val >> 20) & 15;
            st.values.quiet_hours.from_idx = (r.int_val >> 24) & 15;
            st.values.quiet_hours.to_idx = (r.int_val >> 28) & 15;
            st.channel_filter = (r.int_val >> 32) & 7;
            st.open_menu = (r.int_val >> 36) & 31;
            st.toast_code = (r.int_val >> 42) & 31;
            st.sidebar_open = !r.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized {
            st.active_nav = r2.int_val;
        }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        var v: i64 = st.values.channels_packed & 0xFFFF;
        if st.values.digest_enabled { v = v | (1 << 16); }
        if st.values.weekly_report { v = v | (1 << 17); }
        if st.values.quiet_hours.enabled { v = v | (1 << 18); }
        v = v | ((st.values.digest_time_idx & 15) << 20);
        v = v | ((st.values.quiet_hours.from_idx & 15) << 24);
        v = v | ((st.values.quiet_hours.to_idx & 15) << 28);
        v = v | ((st.channel_filter & 7) << 32);
        v = v | ((st.open_menu & 31) << 36);
        v = v | ((st.toast_code & 31) << 42);
        r.int_val = v;
        r.bool_val = !st.sidebar_open;
    }
    {
        let r2 .= ui.state_of(sid2);
        r2.initialized = true;
        r2.int_val = st.active_nav;
    }
    el
}
