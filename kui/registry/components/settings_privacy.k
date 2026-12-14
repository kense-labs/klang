// SettingsPrivacy — Personal privacy settings with ad measurement, product analytics,
// model training controls, expandable browser cookie preferences & footprint bar,
// product email subscription, active device sessions with revocation, workspace/public
// shared-chat links with view bars & revocation, and ZIP export / delete-all-chats danger zone.
// Source-to-source pure-K port of KUI registry/src/components/settings_privacy.rs.

namespace kui_settings_privacy;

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

let SIGN_OUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let LAPTOP_SVG: const u8[:] = "<path d=\"M20.4999 16.5V8.5C20.4999 6.14298 20.4999 4.96447 19.7676 4.23223C19.0354 3.5 17.8569 3.5 15.4999 3.5H8.49988C6.14286 3.5 4.96434 3.5 4.23211 4.23223C3.49988 4.96447 3.49988 6.14298 3.49988 8.5V16.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M21.9841 20.5H2.01567C1.63273 20.5 1.38367 20.1088 1.55493 19.7764L3.49988 16.5H20.4999L22.4448 19.7764C22.6161 20.1088 22.367 20.5 21.9841 20.5Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let MOBILE_SVG: const u8[:] = "<path d=\"M13.5 2H10.5C8.14298 2 6.96447 2 6.23223 2.73223C5.5 3.46447 5.5 4.64298 5.5 7V17C5.5 19.357 5.5 20.5355 6.23223 21.2678C6.96447 22 8.14298 22 10.5 22H13.5C15.857 22 17.0355 22 17.7678 21.2678C18.5 20.5355 18.5 19.357 18.5 17V7C18.5 4.64298 18.5 3.46447 17.7678 2.73223C17.0355 2 15.857 2 13.5 2Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.125 19H12M12.25 19C12.25 19.1381 12.1381 19.25 12 19.25C11.8619 19.25 11.75 19.1381 11.75 19C11.75 18.8619 11.8619 18.75 12 18.75C12.1381 18.75 12.25 18.8619 12.25 19Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let DESKTOP_SVG: const u8[:] = "<path d=\"M14 21H16M14 21C13.1716 21 12.5 20.3284 12.5 19.5V17L12 17M14 21H10M10 21H8M10 21C10.8284 21 11.5 20.3284 11.5 19.5V17L12 17M12 17V21\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M16 3H8C5.17157 3 3.75736 3 2.87868 3.87868C2 4.75736 2 6.17157 2 9V11C2 13.8284 2 15.2426 2.87868 16.1213C3.75736 17 5.17157 17 8 17H16C18.8284 17 20.2426 17 21.1213 16.1213C22 15.2426 22 13.8284 22 11V9C22 6.17157 22 4.75736 21.1213 3.87868C20.2426 3 18.8284 3 16 3Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let CHAT_DOTS_SVG: const u8[:] = "<path d=\"M21.5 12C21.5 17.2467 17.2467 21.5 12 21.5C10.3719 21.5 8.8394 21.0904 7.5 20.3687C5.63177 19.362 4.37462 20.2979 3.26592 20.4658C3.09774 20.4913 2.93024 20.4302 2.80997 20.31C2.62741 20.1274 2.59266 19.8451 2.6935 19.6074C3.12865 18.5818 3.5282 16.6382 2.98341 15C2.6698 14.057 2.5 13.0483 2.5 12C2.5 6.75329 6.75329 2.5 12 2.5C17.2467 2.5 21.5 6.75329 21.5 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.1257 12H12.0007M8.125 12H8M16.125 12H16M12.2507 12C12.2507 12.1381 12.1388 12.25 12.0007 12.25C11.8627 12.25 11.7507 12.1381 11.7507 12C11.7507 11.8619 11.8627 11.75 12.0007 11.75C12.1388 11.75 12.2507 11.8619 12.2507 12ZM8.25 12C8.25 12.1381 8.13807 12.25 8 12.25C7.86193 12.25 7.75 12.1381 7.75 12C7.75 11.8619 7.86193 11.75 8 11.75C8.13807 11.75 8.25 11.8619 8.25 12ZM16.25 12C16.25 12.1381 16.1381 12.25 16 12.25C15.8619 12.25 15.75 12.1381 15.75 12C15.75 11.8619 15.8619 11.75 16 11.75C16.1381 11.75 16.25 11.8619 16.25 12Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let CHECK_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.1\"/>";

enum SessionDevice { Laptop, Mobile, Desktop }
enum SharedChatScope { Workspace, Public }

struct PrivacySession {
    id: const u8[:],
    device: SessionDevice,
    name: const u8[:],
    meta: const u8[:],
    current: bool,
}

struct SharedChatLink {
    id: const u8[:],
    title: const u8[:],
    scope: SharedChatScope,
    shared: const u8[:],
    views: i64,
    url: const u8[:],
}

struct BrowserCookiePrefs {
    functional: bool = true,
    performance: bool = false,
}

struct PrivacyValues {
    ad_measurement: bool = false,
    product_analytics: bool = true,
    model_training: bool = false,
    cookies: BrowserCookiePrefs = BrowserCookiePrefs {},
    product_emails: bool = false,
    sessions_mask: i64 = 7, // bits 0..2 active (bit 0 = current device)
    chats_mask: i64 = 7,    // bits 0..2 active
}

struct SettingsPrivacyUser {
    name: const u8[:] = "Alex Morgan",
    email: const u8[:] = "alex@acme.com",
}

struct State {
    id_str: const u8[:],
    workspace: const u8[:] = "Acme",
    user: SettingsPrivacyUser = SettingsPrivacyUser {},
    values: PrivacyValues = PrivacyValues {},
    cookies_open: bool = false,
    active_scope: i64 = 0, // 0=Workspace, 1=Public
    copied_chat_idx: i64 = -1,
    export_banner_open: bool = false,
    delete_confirm_open: bool = false,
    toast_code: i64 = 0,
    active_nav: i64 = 3,
    sidebar_open: bool = true,
}

fn new(id: const u8[:] = "settings-privacy") -> State {
    State { id_str: id, .. }
}

fn session_item(idx: i64) -> PrivacySession {
    if idx == 0 {
        PrivacySession { id: "chrome-macos", device: SessionDevice.Laptop, name: "Chrome on macOS", meta: "Vienna, Austria · Signed in with Google · 82.214.130.34", current: true }
    } else if idx == 1 {
        PrivacySession { id: "safari-iphone", device: SessionDevice.Mobile, name: "Safari on iPhone", meta: "Vienna, Austria · Active 3 hours ago", current: false }
    } else {
        PrivacySession { id: "desktop-windows", device: SessionDevice.Desktop, name: "Desktop app on Windows", meta: "Berlin, Germany · Active 6 days ago", current: false }
    }
}

fn shared_chat_item(idx: i64) -> SharedChatLink {
    if idx == 0 {
        SharedChatLink { id: "q4-pricing", title: "Q4 pricing review with Finance", scope: SharedChatScope.Workspace, shared: "Shared 2 days ago", views: 14, url: "https://app.workspace.ai/share/q4-pricing" }
    } else if idx == 1 {
        SharedChatLink { id: "onboarding-checklist", title: "Onboarding checklist for new hires", scope: SharedChatScope.Workspace, shared: "Shared last week", views: 31, url: "https://app.workspace.ai/share/onboarding-checklist" }
    } else {
        SharedChatLink { id: "prompt-eval", title: "Prompt evaluation benchmark notes", scope: SharedChatScope.Public, shared: "Shared 5 days ago", views: 89, url: "https://app.workspace.ai/p/prompt-eval" }
    }
}

fn render_device_icon(ui: kui_ui::Ui&, d: SessionDevice, side: f32, col: kgpui::Hsla) -> kui_ui::El {
    match d {
        Laptop => kui::pro_svg(ui, LAPTOP_SVG, side, 24.0, col),
        Mobile => kui::pro_svg(ui, MOBILE_SVG, side, 24.0, col),
        Desktop => kui::pro_svg(ui, DESKTOP_SVG, side, 24.0, col),
    }
}

fn scope_matches(active_scope: i64, s: SharedChatScope) -> bool {
    match s {
        Workspace => active_scope == 0,
        Public => active_scope == 1,
    }
}

fn toast_msg(ui: const kui_ui::Ui&, code: i64) -> const u8[:] {
    if code == 1 { kui::tr(ui, "Ad measurement enabled", "已开启广告归因测量") }
    else if code == 2 { kui::tr(ui, "Ad measurement disabled", "已关闭广告归因测量") }
    else if code == 3 { kui::tr(ui, "Product analytics enabled", "已开启产品使用统计") }
    else if code == 4 { kui::tr(ui, "Product analytics disabled", "已关闭产品使用统计") }
    else if code == 5 { kui::tr(ui, "Model training enabled", "已允许脱敏对话用于模型改进") }
    else if code == 6 { kui::tr(ui, "Model training disabled", "已禁止使用对话训练模型") }
    else if code == 7 { kui::tr(ui, "Cookie preferences saved", "Cookie 偏好已保存") }
    else if code == 8 { kui::tr(ui, "Subscribed to product updates", "已订阅产品更新邮件") }
    else if code == 9 { kui::tr(ui, "Unsubscribed from product updates", "已退订产品更新邮件") }
    else if code == 10 { kui::tr(ui, "Session signed out", "已退出该设备登录") }
    else if code == 11 { kui::tr(ui, "Signed out other devices", "已退出其他所有设备") }
    else if code == 12 { kui::tr(ui, "Link copied to clipboard", "链接已复制到剪贴板") }
    else if code == 13 { kui::tr(ui, "Shared link revoked", "已停止共享并使链接失效") }
    else if code == 14 { kui::tr(ui, "Preparing export archive – we'll email your download link", "正在打包导出归档，完成后将发送下载链接至你的邮箱") }
    else if code == 15 { kui::tr(ui, "All chats deleted", "已删除全部对话记录") }
    else if code == 16 { kui::tr(ui, "Opening privacy policy…", "正在打开隐私政策…") }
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

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let root_id = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 860.0;
    let tile_bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
    let btn_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card };
    let active_pill_bg = if p.dark { kui_ui::rgb(0x2c2c2f) } else { p.card };

    // ── 1. Data and cookies card ─────────────────────────────────────────────────
    let policy_eid = kui_ui::eid_child(root_id, "privacy-policy-link");
    if ui.was_clicked(policy_eid) { st.toast_code = 16; }
    let policy_link = kui_ui::div(ui)
        .id_u64(policy_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(2.0)
        .border_b_1()
        .border_color(p.line_strong)
        .cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Privacy policy", "隐私政策")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.ExternalArrow, 11.0, p.ink));

    let ad_sw, ad_tog = kui::pro_switch(ui, str(st.id_str, "-ad-sw"), st.values.ad_measurement, kui::tr(ui, "Ad measurement", "广告归因测量"));
    if ad_tog { st.toast_code = if st.values.ad_measurement { 1 } else { 2 }; }

    let an_sw, an_tog = kui::pro_switch(ui, str(st.id_str, "-an-sw"), st.values.product_analytics, kui::tr(ui, "Product analytics", "产品使用分析"));
    if an_tog { st.toast_code = if st.values.product_analytics { 3 } else { 4 }; }

    let tr_sw, tr_tog = kui::pro_switch(ui, str(st.id_str, "-tr-sw"), st.values.model_training, kui::tr(ui, "Improve models with my chats", "允许使用我的对话改进模型"));
    if tr_tog { st.toast_code = if st.values.model_training { 5 } else { 6 }; }

    let cookies_btn_eid = kui_ui::eid_child(root_id, "manage-cookies-btn");
    if ui.was_clicked(cookies_btn_eid) { st.cookies_open = !st.cookies_open; }
    let manage_cookies_btn = kui_ui::div(ui)
        .id_u64(cookies_btn_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .flex_none()
        .h(28.0)
        .px_pad(10.0)
        .rounded(6.0)
        .bg(btn_bg)
        .hover_bg(p.hover)
        .border_1()
        .border_color(if st.cookies_open { p.ink } else { p.line_strong })
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Manage cookies", "管理 Cookie")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());

    var data_card = kui_ui::div(ui)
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
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Ad measurement", "广告归因测量")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .flex_wrap()
                                .items_center()
                                .gap(5.0)
                                .child(
                                    kui_ui::text_el(
                                        ui,
                                        kui::tr(
                                            ui,
                                            "Shares a hashed email and sign-up events with ad partners, so we can tell which ads work.",
                                            "向广告合作方共享哈希处理后的邮箱与注册事件，用于评估广告效果。",
                                        ),
                                    )
                                    .text_size(12.0)
                                    .text_color(p.muted),
                                )
                                .child(policy_link),
                        ),
                )
                .child(ad_sw),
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
                .gap(20.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Product analytics", "产品使用分析")).text_size(13.0).font_medium().text_color(p.strong))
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
                            .text_color(p.muted),
                        ),
                )
                .child(an_sw),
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
                .gap(20.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Improve models with my chats", "允许使用我的对话改进模型")).text_size(13.0).font_medium().text_color(p.strong))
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
                            .text_color(p.muted),
                        ),
                )
                .child(tr_sw),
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
                .gap(20.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Cookies on this browser", "此浏览器的 Cookie")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(
                            kui_ui::text_el(ui, kui::tr(ui, "Choose which cookies this device may keep", "选择当前设备允许保留的 Cookie 类别"))
                                .text_size(12.0)
                                .text_color(p.muted),
                        ),
                )
                .child(manage_cookies_btn),
        );

    if st.cookies_open {
        let cf_sw, cf_tog = kui::pro_switch(ui, str(st.id_str, "-cf-sw"), st.values.cookies.functional, kui::tr(ui, "Functional preferences", "功能偏好 Cookie"));
        if cf_tog { st.toast_code = 7; }

        let cp_sw, cp_tog = kui::pro_switch(ui, str(st.id_str, "-cp-sw"), st.values.cookies.performance, kui::tr(ui, "Performance & crash reports", "性能与异常诊断"));
        if cp_tog { st.toast_code = 7; }

        data_card = data_card.child(
            kui_ui::div(ui)
                .pl(16.0)
                .pr(12.0)
                .pb(12.0)
                .child(
                    kui_ui::div(ui)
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
                                        .min_w(0.0)
                                        .flex_col()
                                        .gap(1.0)
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Essential cookies", "必要 Cookie")).text_size(13.0).font_medium().text_color(p.strong))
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
                                            .text_color(p.muted),
                                        ),
                                )
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Always on", "始终启用")).flex_none().text_size(12.0).text_color(p.faint).whitespace_nowrap()),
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
                                        .min_w(0.0)
                                        .flex_col()
                                        .gap(1.0)
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Functional preferences", "功能偏好 Cookie")).text_size(13.0).font_medium().text_color(p.strong))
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
                                            .text_color(p.muted),
                                        ),
                                )
                                .child(cf_sw),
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
                                        .min_w(0.0)
                                        .flex_col()
                                        .gap(1.0)
                                        .child(kui_ui::text_el(ui, kui::tr(ui, "Performance & crash reports", "性能与异常诊断")).text_size(13.0).font_medium().text_color(p.strong))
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
                                            .text_color(p.muted),
                                        ),
                                )
                                .child(cp_sw),
                        ),
                ),
        );
    }

    var enabled_controls: i64 = 0;
    if st.values.ad_measurement { enabled_controls += 1; }
    if st.values.product_analytics { enabled_controls += 1; }
    if st.values.model_training { enabled_controls += 1; }
    if st.values.cookies.functional { enabled_controls += 1; }
    if st.values.cookies.performance { enabled_controls += 1; }
    let footprint_ratio: f32 = enabled_controls / 5.0;

    data_card = data_card.child(
        kui_ui::div(ui)
            .py_pad(9.0)
            .pl(16.0)
            .pr(12.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(16.0)
            .child(
                kui_ui::text_el(
                    ui,
                    str(kui::tr(ui, "Optional telemetry & cookies enabled", "已启用的可选数据与 Cookie"), ": ", enabled_controls, "/5"),
                )
                .text_size(11.5)
                .text_color(p.faint),
            )
            .child(
                kui_ui::div(ui)
                    .w(112.0)
                    .flex_none()
                    .child(kui::pro_spring_bar(ui, footprint_ratio, p.ink.opacity(0.65), 4.0)),
            ),
    );

    // ── 2. Emails card ───────────────────────────────────────────────────────────
    var email_btn = kui_ui::div(ui);
    var email_clicked = false;
    if st.values.product_emails {
        let eb, ec = kui::pro_btn_icon(ui, str(st.id_str, "-emails-btn"), kui::ProIcon.Check, kui::tr(ui, "Subscribed", "已订阅"), kui::ProBtnStyle.Secondary, 28.0);
        email_btn = eb;
        email_clicked = ec;
    } else {
        let eb, ec = kui::pro_btn(ui, str(st.id_str, "-emails-btn"), kui::tr(ui, "Subscribe", "订阅"), kui::ProBtnStyle.Primary, 28.0);
        email_btn = eb;
        email_clicked = ec;
    }
    if email_clicked {
        st.values.product_emails = !st.values.product_emails;
        st.toast_code = if st.values.product_emails { 8 } else { 9 };
    }

    let emails_card = kui_ui::div(ui)
        .mt(12.0)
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
        .gap(20.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Product updates", "产品动态更新")).text_size(13.0).font_medium().text_color(p.strong))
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
                    .text_color(p.muted),
                ),
        )
        .child(email_btn);

    // ── 3. Active sessions section ───────────────────────────────────────────────
    let other_sessions = ((st.values.sessions_mask >> 1) & 1) + ((st.values.sessions_mask >> 2) & 1);
    var sessions_hdr = kui_ui::div(ui)
        .flex_row()
        .items_end()
        .justify_between()
        .gap(20.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Active sessions", "活跃会话")).text_size(14.0).font_medium().text_color(p.strong))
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
                    .text_size(13.0)
                    .text_color(p.muted),
                ),
        );

    if other_sessions > 0 {
        let so_all_eid = kui_ui::eid_child(root_id, "sign-out-others-btn");
        if ui.was_clicked(so_all_eid) {
            st.values.sessions_mask = 1;
            st.toast_code = 11;
        }
        sessions_hdr = sessions_hdr.child(
            kui_ui::div(ui)
                .id_u64(so_all_eid)
                .role(kgpui::Role.Button)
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
                .flex_row()
                .items_center()
                .gap(5.0)
                .cursor_pointer()
                .child(kui::pro_svg(ui, SIGN_OUT_SVG, 14.0, 24.0, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Sign out others", "退出其他设备")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap()),
        );
    }

    var sessions_card = kui_ui::div(ui)
        .mt(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col();

    var s_shown: i64 = 0;
    var si: i64 = 0;
    while si < 3 {
        if ((st.values.sessions_mask >> si) & 1) != 0 {
            let sess = session_item(si);
            var title_row = kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(8.0)
                .child(kui_ui::text_el(ui, sess.name).text_size(13.0).font_medium().text_color(p.strong));
            if sess.current {
                title_row = title_row.child(
                    kui_ui::div(ui)
                        .px_pad(7.0)
                        .py_pad(1.0)
                        .rounded_full()
                        .bg(p.green_soft)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "This device", "当前设备")).text_size(11.0).font_medium().text_color(p.green_ink).whitespace_nowrap()),
                );
            }

            var row = kui_ui::div(ui)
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
                        .flex_1()
                        .min_w(0.0)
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
                                .child(render_device_icon(ui, sess.device, 16.0, p.muted)),
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .gap(2.0)
                                .child(title_row)
                                .child(kui_ui::text_el(ui, sess.meta).text_size(12.0).text_color(p.muted)),
                        ),
                );
            if s_shown > 0 { row = row.border_t_1().border_color(p.line); }
            if !sess.current {
                let so_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "signout-sess"), si);
                if ui.was_clicked(so_eid) {
                    st.values.sessions_mask = st.values.sessions_mask & ~(1 << si);
                    st.toast_code = 10;
                }
                row = row.child(
                    kui_ui::div(ui)
                        .id_u64(so_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .flex_none()
                        .h(28.0)
                        .px_pad(10.0)
                        .rounded(6.0)
                        .bg(btn_bg)
                        .hover_bg(p.hover)
                        .border_1()
                        .border_color(p.line_strong)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Sign out", "退出")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap()),
                );
            }
            sessions_card = sessions_card.child(row);
            s_shown += 1;
        }
        si += 1;
    }

    // ── 4. Shared chats section ──────────────────────────────────────────────────
    var ws_count: i64 = 0;
    var pub_count: i64 = 0;
    var ci_cnt: i64 = 0;
    while ci_cnt < 3 {
        if ((st.values.chats_mask >> ci_cnt) & 1) != 0 {
            let item = shared_chat_item(ci_cnt);
            if scope_matches(0, item.scope) { ws_count += 1; } else { pub_count += 1; }
        }
        ci_cnt += 1;
    }

    let ws_tab_eid = kui_ui::eid_child(root_id, "tab-workspace");
    let pub_tab_eid = kui_ui::eid_child(root_id, "tab-public");
    if ui.was_clicked(ws_tab_eid) { st.active_scope = 0; }
    if ui.was_clicked(pub_tab_eid) { st.active_scope = 1; }

    let ws_active = st.active_scope == 0;
    let pub_active = st.active_scope == 1;

    var ws_tab = kui_ui::div(ui)
        .id_u64(ws_tab_eid)
        .role(kgpui::Role.Tab)
        .tab_index(0)
        .h(24.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(if ws_active { active_pill_bg } else { kgpui::transparent_black() })
        .hover_bg(if ws_active { active_pill_bg } else { p.hover })
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "In the workspace", "工作区内")).text_size(12.0).font_medium().text_color(if ws_active { p.ink } else { p.text }).whitespace_nowrap())
        .child(
            kui_ui::div(ui)
                .min_w(15.0)
                .h(15.0)
                .px_pad(4.0)
                .rounded(4.0)
                .bg(if ws_active { p.chip } else { p.chip_hover })
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, str(ws_count)).text_size(10.5).text_color(if ws_active { p.ink } else { p.text })),
        );
    if ws_active { ws_tab = ws_tab.border_1().border_color(p.line); }

    var pub_tab = kui_ui::div(ui)
        .id_u64(pub_tab_eid)
        .role(kgpui::Role.Tab)
        .tab_index(0)
        .h(24.0)
        .px_pad(8.0)
        .rounded(6.0)
        .bg(if pub_active { active_pill_bg } else { kgpui::transparent_black() })
        .hover_bg(if pub_active { active_pill_bg } else { p.hover })
        .flex_row()
        .items_center()
        .gap(5.0)
        .cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Public links", "公开链接")).text_size(12.0).font_medium().text_color(if pub_active { p.ink } else { p.text }).whitespace_nowrap())
        .child(
            kui_ui::div(ui)
                .min_w(15.0)
                .h(15.0)
                .px_pad(4.0)
                .rounded(4.0)
                .bg(if pub_active { p.chip } else { p.chip_hover })
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, str(pub_count)).text_size(10.5).text_color(if pub_active { p.ink } else { p.text })),
        );
    if pub_active { pub_tab = pub_tab.border_1().border_color(p.line); }

    let tabs_bar = kui_ui::div(ui)
        .mt(12.0)
        .flex_row()
        .child(
            kui_ui::div(ui)
                .p(2.0)
                .rounded(8.0)
                .bg(p.chip)
                .flex_row()
                .items_center()
                .gap(2.0)
                .child(ws_tab)
                .child(pub_tab),
        );

    let vis_count = if st.active_scope == 0 { ws_count } else { pub_count };
    var shared_content = kui_ui::div(ui).mt(8.0);
    if vis_count == 0 {
        let empty_title = if st.active_scope == 0 {
            kui::tr(ui, "No shared chats", "暂无共享对话")
        } else {
            kui::tr(ui, "No public links", "暂无公开链接")
        };
        let empty_cap = if st.active_scope == 0 {
            kui::tr(ui, "Chats you share with members in your workspace appear here.", "与工作区成员通过链接共享的对话将显示在这里。")
        } else {
            kui::tr(ui, "Chats shared with anyone who has the link appear here.", "开启公开访问链接的对话将显示在这里。")
        };
        shared_content = shared_content.child(
            kui_ui::div(ui)
                .rounded(12.0)
                .bg(frame_bg)
                .border_1()
                .border_color(p.line)
                .child(kui::pro_empty_state(ui, kui::ProIcon.Link, empty_title, empty_cap)),
        );
    } else {
        var chat_card = kui_ui::div(ui)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col();

        var c_shown: i64 = 0;
        var ci: i64 = 0;
        while ci < 3 {
            if ((st.values.chats_mask >> ci) & 1) != 0 {
                let chat = shared_chat_item(ci);
                if scope_matches(st.active_scope, chat.scope) {
                    let copy_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "copy-chat"), ci);
                    let stop_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "stop-chat"), ci);
                    if ui.was_clicked(copy_eid) {
                        st.copied_chat_idx = ci;
                        st.toast_code = 12;
                    }
                    if ui.was_clicked(stop_eid) {
                        st.values.chats_mask = st.values.chats_mask & ~(1 << ci);
                        if st.copied_chat_idx == ci { st.copied_chat_idx = -1; }
                        st.toast_code = 13;
                    }
                    let is_copied = st.copied_chat_idx == ci;
                    var view_ratio: f32 = chat.views / 89.0;
                    if view_ratio < 0.08 { view_ratio = 0.08; }
                    if view_ratio > 1.0 { view_ratio = 1.0; }

                    let copy_btn = kui_ui::div(ui)
                        .id_u64(copy_eid)
                        .role(kgpui::Role.Button)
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
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .gap(5.0)
                        .cursor_pointer()
                        .child(if is_copied {
                            kui::pro_svg(ui, CHECK_SVG, 14.0, 24.0, p.green_ink)
                        } else {
                            kui::pro_icon(ui, kui::ProIcon.Copy, 14.0, p.muted)
                        })
                        .child(
                            kui_ui::text_el(
                                ui,
                                if is_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy link", "复制链接") },
                            )
                            .text_size(12.5)
                            .font_medium()
                            .text_color(if is_copied { p.green_ink } else { p.ink })
                            .whitespace_nowrap(),
                        );

                    let stop_btn = kui_ui::div(ui)
                        .id_u64(stop_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .size(28.0)
                        .flex_none()
                        .rounded(7.0)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted));

                    var crow = kui_ui::div(ui)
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
                                .flex_1()
                                .min_w(0.0)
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
                                        .child(kui::pro_svg(ui, CHAT_DOTS_SVG, 15.0, 24.0, p.muted)),
                                )
                                .child(
                                    kui_ui::div(ui)
                                        .flex_1()
                                        .min_w(0.0)
                                        .flex_col()
                                        .gap(2.0)
                                        .child(kui_ui::text_el(ui, chat.title).truncate().text_size(13.0).font_medium().text_color(p.strong))
                                        .child(
                                            kui_ui::div(ui)
                                                .flex_row()
                                                .flex_wrap()
                                                .items_center()
                                                .gap(5.0)
                                                .child(kui_ui::text_el(ui, chat.shared).text_size(12.0).text_color(p.muted))
                                                .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.muted))
                                                .child(kui::pro_icon(ui, kui::ProIcon.Eye, 12.0, p.faint))
                                                .child(kui_ui::text_el(ui, str(chat.views, " ", kui::tr(ui, "views", "次浏览"))).text_size(12.0).text_color(p.muted))
                                                .child(
                                                    kui_ui::div(ui)
                                                        .w(38.0)
                                                        .ml(2.0)
                                                        .flex_none()
                                                        .child(kui::pro_spring_bar(ui, view_ratio, p.muted.opacity(0.75), 3.5)),
                                                ),
                                        ),
                                ),
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_none()
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(copy_btn)
                                .child(stop_btn),
                        );
                    if c_shown > 0 { crow = crow.border_t_1().border_color(p.line); }
                    chat_card = chat_card.child(crow);
                    c_shown += 1;
                }
            }
            ci += 1;
        }
        shared_content = shared_content.child(chat_card);
    }

    // ── 5. Danger zone section ───────────────────────────────────────────────────
    let export_btn, export_clicked = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-export-btn"),
        kui::ProIcon.Download,
        kui::tr(ui, "Export", "导出"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    if export_clicked {
        st.export_banner_open = true;
        st.toast_code = 14;
    }

    let del_trig_eid = kui_ui::eid_child(root_id, "delete-all-chats-btn");
    if ui.was_clicked(del_trig_eid) {
        st.delete_confirm_open = !st.delete_confirm_open;
    }
    let delete_trigger_btn = kui_ui::div(ui)
        .id_u64(del_trig_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .flex_none()
        .h(30.0)
        .pl(12.0)
        .pr(10.0)
        .rounded(8.0)
        .border_1()
        .border_color(p.red.opacity(0.35))
        .hover_bg(p.red.opacity(0.08))
        .flex_row()
        .items_center()
        .justify_center()
        .gap(6.0)
        .cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Delete all chats", "删除全部对话")).text_size(13.0).font_medium().text_color(p.red).whitespace_nowrap())
        .child(kui::pro_icon(ui, kui::ProIcon.Trash, 14.0, p.red));

    var danger_card = kui_ui::div(ui)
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
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Export my data", "导出我的数据")).text_size(13.0).font_medium().text_color(p.strong))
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
                            .text_color(p.muted),
                        ),
                )
                .child(export_btn),
        );

    if st.export_banner_open {
        let dism_eid = kui_ui::eid_child(root_id, "dismiss-export-banner-btn");
        if ui.was_clicked(dism_eid) { st.export_banner_open = false; }

        danger_card = danger_card.child(
            kui_ui::div(ui)
                .py_pad(10.0)
                .pl(16.0)
                .pr(12.0)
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
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.green_ink))
                        .child(
                            kui_ui::text_el(
                                ui,
                                str(
                                    kui::tr(ui, "Archive requested — a ZIP download link will be sent to ", "已提交导出请求——ZIP 下载链接将发送至 "),
                                    st.user.email,
                                ),
                            )
                            .flex_1()
                            .min_w(0.0)
                            .truncate()
                            .text_size(12.0)
                            .text_color(p.text),
                        ),
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(dism_eid)
                        .role(kgpui::Role.Button)
                        .tab_index(0)
                        .flex_none()
                        .h(24.0)
                        .px_pad(8.0)
                        .rounded(6.0)
                        .hover_bg(p.hover)
                        .flex_row()
                        .items_center()
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Dismiss", "关闭")).text_size(12.0).text_color(p.muted).whitespace_nowrap()),
                ),
        );
    }

    danger_card = danger_card.child(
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
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Delete all chats", "删除全部对话")).text_size(13.0).font_medium().text_color(p.strong))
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
                        .text_color(p.muted),
                    ),
            )
            .child(delete_trigger_btn),
    );

    if st.delete_confirm_open {
        let cancel_btn, cancel_clicked = kui::pro_btn(ui, str(st.id_str, "-cancel-del-btn"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Secondary, 28.0);
        if cancel_clicked { st.delete_confirm_open = false; }
        let conf_eid = kui_ui::eid_child(root_id, "confirm-delete-chats-btn");
        if ui.was_clicked(conf_eid) {
            st.delete_confirm_open = false;
            st.values.chats_mask = 0;
            st.copied_chat_idx = -1;
            st.toast_code = 15;
        }
        let conf_btn = kui_ui::div(ui)
            .id_u64(conf_eid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .flex_none()
            .h(28.0)
            .px_pad(12.0)
            .rounded(7.0)
            .bg(p.red)
            .hover_bg(p.red.opacity(0.88))
            .flex_row()
            .items_center()
            .justify_center()
            .cursor_pointer()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Delete forever", "确认删除")).text_size(12.5).font_medium().text_color(kui_ui::rgb(0xffffff)).whitespace_nowrap());

        danger_card = danger_card.child(
            kui_ui::div(ui)
                .pt(12.0)
                .pb(14.0)
                .pl(16.0)
                .pr(12.0)
                .border_t_1()
                .border_color(p.line)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(16.0)
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Delete every chat you started? Shared links break immediately and cannot be undone.",
                            "确定删除你发起的所有对话吗？所有共享链接将立即失效且无法撤销。",
                        ),
                    )
                    .flex_1()
                    .min_w(0.0)
                    .text_size(12.5)
                    .text_color(p.ink),
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .child(cancel_btn)
                        .child(conf_btn),
                ),
        );
    }

    let page = kui_ui::div(ui)
        .w_full()
        .max_w(760.0)
        .flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Privacy", "隐私")).text_size(24.0).font_medium().text_color(p.strong))
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(ui, "Decide what you share and where you're signed in.", "管理你共享的数据与已登录的设备。"),
            )
            .mt(4.0)
            .text_size(13.0)
            .text_color(p.text),
        )
        .child(
            kui_ui::div(ui)
                .mt(28.0)
                .flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Data and cookies", "数据与 Cookie")).text_size(14.0).font_medium().text_color(p.strong))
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
                    .text_color(p.muted),
                )
                .child(data_card),
        )
        .child(
            kui_ui::div(ui)
                .mt(28.0)
                .flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Emails", "邮件订阅")).text_size(14.0).font_medium().text_color(p.strong))
                .child(emails_card),
        )
        .child(
            kui_ui::div(ui)
                .mt(28.0)
                .flex_col()
                .child(sessions_hdr)
                .child(sessions_card),
        )
        .child(
            kui_ui::div(ui)
                .mt(28.0)
                .flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Shared chats", "已共享对话")).text_size(14.0).font_medium().text_color(p.strong))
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
                    .text_size(13.0)
                    .text_color(p.muted),
                )
                .child(tabs_bar)
                .child(shared_content),
        )
        .child(
            kui_ui::div(ui)
                .mt(28.0)
                .flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Danger zone", "危险操作")).text_size(14.0).font_medium().text_color(p.strong))
                .child(danger_card),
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
    let sid = kui_ui::eid_hash("demo:settings-privacy");
    let sid2 = kui_ui::eid_child(sid, "s2");
    var st = new("settings-privacy");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let v = r.int_val;
            st.values.ad_measurement = ((v >> 0) & 1) != 0;
            st.values.product_analytics = ((v >> 1) & 1) != 0;
            st.values.model_training = ((v >> 2) & 1) != 0;
            st.values.cookies.functional = ((v >> 3) & 1) != 0;
            st.values.cookies.performance = ((v >> 4) & 1) != 0;
            st.values.product_emails = ((v >> 5) & 1) != 0;
            st.cookies_open = ((v >> 6) & 1) != 0;
            st.export_banner_open = ((v >> 7) & 1) != 0;
            st.delete_confirm_open = ((v >> 8) & 1) != 0;
            st.values.sessions_mask = (v >> 10) & 7;
            st.values.chats_mask = (v >> 14) & 7;
            st.active_scope = (v >> 18) & 1;
            st.copied_chat_idx = ((v >> 20) & 7) - 1;
            st.toast_code = (v >> 24) & 31;
            st.sidebar_open = !r.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized { st.active_nav = r2.int_val; }
    }
    let el = st.render(ui);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        var v: i64 = 0;
        if st.values.ad_measurement { v = v | (1 << 0); }
        if st.values.product_analytics { v = v | (1 << 1); }
        if st.values.model_training { v = v | (1 << 2); }
        if st.values.cookies.functional { v = v | (1 << 3); }
        if st.values.cookies.performance { v = v | (1 << 4); }
        if st.values.product_emails { v = v | (1 << 5); }
        if st.cookies_open { v = v | (1 << 6); }
        if st.export_banner_open { v = v | (1 << 7); }
        if st.delete_confirm_open { v = v | (1 << 8); }
        v = v | ((st.values.sessions_mask & 7) << 10);
        v = v | ((st.values.chats_mask & 7) << 14);
        v = v | ((st.active_scope & 1) << 18);
        v = v | (((st.copied_chat_idx + 1) & 7) << 20);
        v = v | ((st.toast_code & 31) << 24);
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
