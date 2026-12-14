// SettingsSecurity — Workspace security settings with security posture bar, email domain
// verification & DNS TXT record instructions, join-by-domain & SAML SSO switches, two-step
// verification with TOTP notice, session length picker, copyable SAML SP Audience URI / ACS URL
// + editable IdP Metadata URL, CIDR IP allowlist, and confirmed sign-out-everyone danger zone.
// Source-to-source pure-K port of KUI registry/src/components/settings_security.rs.

namespace kui_settings_security;

import std;
import math;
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

let INFO_CIRCLE_SVG: const u8[:] = "<circle cx=\"12\" cy=\"12\" r=\"10\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12 16V12\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M12.125 8.25H12M12.25 8.25C12.25 8.11193 12.1381 8 12 8C11.8619 8 11.75 8.11193 11.75 8.25C11.75 8.38807 11.8619 8.5 12 8.5C12.1381 8.5 12.25 8.38807 12.25 8.25Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let SIGN_OUT_SVG: const u8[:] = "<path d=\"M18 18C18 18.4644 18 18.6965 17.978 18.8918C17.7952 20.5145 16.5145 21.7952 14.8919 21.978C14.6965 22 14.4644 22 14 22H11C7.70017 22 6.05025 22 5.02513 20.9749C4 19.9498 4 18.2998 4 15L4.00001 8.99998C4.00001 5.70016 4.00003 4.05024 5.02514 3.02512C6.05027 2 7.70018 2 11 2H14C14.4644 2 14.6965 2 14.8919 2.02201C16.5145 2.20483 17.7952 3.48547 17.978 5.10816C18 5.30347 18 5.53565 18 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/><path d=\"M8.07612 11.1183C8 11.3021 8 11.535 8 12.001C8 12.4669 8 12.6999 8.07612 12.8837C8.17761 13.1287 8.37229 13.3234 8.61732 13.4249C8.80109 13.501 9.03406 13.501 9.5 13.501H14.5C14.5002 15.2503 14.511 16.1299 15.0623 16.3858C15.0829 16.3954 15.1037 16.4042 15.1249 16.4124C15.7045 16.6353 16.3999 16.0139 17.7907 14.7711C19.2576 13.4602 19.9912 12.7851 20 11.957C19.9912 11.1289 19.2576 10.4538 17.7907 9.14301C16.3999 7.90018 15.7045 7.27876 15.1249 7.50171C15.1037 7.50985 15.0829 7.51869 15.0623 7.52822C14.5018 7.78844 14.5 8.69318 14.5 10.501H9.5C9.03406 10.501 8.80109 10.501 8.61732 10.5771C8.37229 10.6786 8.17761 10.8733 8.07612 11.1183Z\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.9\"/>";
let CHECK_SVG: const u8[:] = "<path d=\"M5 14L8.5 17.5L19 6.5\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"2.1\"/>";

enum SessionDuration { SevenDays, FourteenDays, ThirtyDays, NinetyDays }

struct SecurityValues {
    // Domain slots: bit0=acme.com, bit1=acme.io, bit2=custom_domain
    dom_active_mask: i64 = 3,
    dom_verified_mask: i64 = 1, // acme.com verified, acme.io pending
    dns_verify_token: const u8[:] = "workspace-verify=7f3a9c",
    join_by_domain: bool = true,
    sso_required: bool = true,
    two_factor_required: bool = false,
    session_length: SessionDuration = SessionDuration.ThirtyDays,
    audience_uri: const u8[:] = "https://app.workspace.ai/saml/acme",
    acs_url: const u8[:] = "https://app.workspace.ai/saml/acme/acs",
    // IP range slots: bit0=custom_range1, bit1=custom_range2
    range_active_mask: i64 = 0,
}

struct State {
    id_str: const u8[:],
    workspace: const u8[:] = "Acme",
    values: SecurityValues = SecurityValues {},
    adding_domain: bool = false,
    domain_draft: u8[..256] = [],
    custom_domain: u8[..256] = [],
    adding_range: bool = false,
    range_draft: u8[..256] = [],
    custom_range1: u8[..256] = [],
    custom_range2: u8[..256] = [],
    metadata_url: u8[..256] = [],
    session_menu_open: bool = false,
    copied_field: i64 = 0, // 0=none, 1=AudienceUri, 2=AcsUrl
    sign_out_confirm_open: bool = false,
    toast_code: i64 = 0,
    active_nav: i64 = 7,
    sidebar_open: bool = true,
}

fn buf_from(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = min(s.len, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn new(id: const u8[:] = "settings-security") -> State {
    State {
        id_str: id,
        metadata_url: buf_from("https://acme.okta.com/app/exk4p2/sso/saml/metadata"),
        ..
    }
}

fn dur_from_i64(v: i64) -> SessionDuration {
    if v == 0 { SessionDuration.SevenDays }
    else if v == 1 { SessionDuration.FourteenDays }
    else if v == 3 { SessionDuration.NinetyDays }
    else { SessionDuration.ThirtyDays }
}

fn dur_to_i64(d: SessionDuration) -> i64 {
    match d {
        SevenDays => 0,
        FourteenDays => 1,
        ThirtyDays => 2,
        NinetyDays => 3,
    }
}

fn dur_label_tr(ui: const kui_ui::Ui&, d: SessionDuration) -> const u8[:] {
    match d {
        SevenDays => kui::tr(ui, "7 days", "7 天"),
        FourteenDays => kui::tr(ui, "14 days", "14 天"),
        ThirtyDays => kui::tr(ui, "30 days", "30 天"),
        NinetyDays => kui::tr(ui, "90 days", "90 天"),
    }
}

fn has_verified_domain(v: SecurityValues) -> bool {
    (v.dom_active_mask & v.dom_verified_mask) != 0
}

fn has_pending_domain(v: SecurityValues) -> bool {
    (v.dom_active_mask & ~v.dom_verified_mask) != 0
}

fn enforce_domain_invariants(v: SecurityValues&) {
    if !has_verified_domain(v) {
        v.join_by_domain = false;
        v.sso_required = false;
    }
}

fn has_dot(s: const u8[:]) -> bool {
    var i: i64 = 0;
    while i < s.len {
        if s[i] == '.' { return true; }
        i += 1;
    }
    false
}

fn toast_msg(ui: const kui_ui::Ui&, code: i64) -> const u8[:] {
    if code == 1 { kui::tr(ui, "Enter a valid domain such as company.com", "请输入有效的企业域名（例如 company.com）") }
    else if code == 2 { kui::tr(ui, "Domain added – add the TXT record to verify", "已添加域名——请配置 TXT 解析记录后点击验证") }
    else if code == 3 { kui::tr(ui, "Domain verified", "域名已完成验证") }
    else if code == 4 { kui::tr(ui, "Domain removed", "已移除该域名") }
    else if code == 5 { kui::tr(ui, "Verify an email domain first to enable joining by domain", "请先验证至少一个企业邮箱域名后再开启") }
    else if code == 6 { kui::tr(ui, "Join by domain enabled", "已允许凭已验证域名自动加入") }
    else if code == 7 { kui::tr(ui, "Join by domain disabled", "已关闭凭域名自动加入") }
    else if code == 8 { kui::tr(ui, "Verify an email domain first to require single sign-on", "请先验证至少一个企业邮箱域名后再开启单点登录") }
    else if code == 9 { kui::tr(ui, "SAML single sign-on required", "已要求使用 SAML 单点登录") }
    else if code == 10 { kui::tr(ui, "SAML single sign-on optional", "已关闭强制 SAML 单点登录") }
    else if code == 11 { kui::tr(ui, "Two-step verification required", "已强制启用两步验证") }
    else if code == 12 { kui::tr(ui, "Two-step verification optional", "已关闭强制两步验证") }
    else if code == 13 { kui::tr(ui, "Session length updated", "会话有效期已更新") }
    else if code == 14 { kui::tr(ui, "Audience URI copied", "已复制 Audience URI") }
    else if code == 15 { kui::tr(ui, "ACS URL copied", "已复制 ACS URL") }
    else if code == 16 { kui::tr(ui, "Enter a valid CIDR range such as 203.0.113.0/24", "请输入有效的 CIDR 网段（例如 203.0.113.0/24）") }
    else if code == 17 { kui::tr(ui, "IP range added", "已添加 IP 白名单网段") }
    else if code == 18 { kui::tr(ui, "IP range removed", "已移除 IP 白名单网段") }
    else if code == 19 { kui::tr(ui, "Every workspace session has been signed out", "已强制退出工作区内所有活跃会话") }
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

fn render_text_box(ui: kui_ui::Ui&, eid: u64, buf: u8[..256]&, placeholder: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    var ed = kui::Editor { id: eid, mode: kui::InputMode.Single, placeholder: placeholder, value: buf, cursor: buf.len, .. };
    let _ = ed.handle_input(ui);
    buf = ed.value;
    let empty = buf.len == 0;
    let shown: const u8[:] = if empty { placeholder } else { buf };
    kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.TextInput)
        .aria_label(placeholder)
        .tab_index(0)
        .flex_1()
        .min_w(0.0)
        .h_full()
        .flex_row()
        .items_center()
        .cursor_text()
        .overflow_hidden()
        .child(kui_ui::text_el(ui, shown).text_size(12.5).text_color(if empty { p.faint } else { p.ink }).whitespace_nowrap().truncate())
}

fn render(st: State&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let root_id = kui_ui::eid_hash(st.id_str);
    let narrow = ui.viewport_w < 860.0;
    let tile_bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };
    let frame_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.03) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.02) };
    let input_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let input_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };
    let readonly_surface = frame_bg;
    let readonly_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.12) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.08) };
    let menu_bg = if p.dark { kui_ui::rgb(0x1f1f22) } else { kui_ui::rgb(0xffffff) };
    let btn_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.card };

    // ── 1. Email domains + Joining ───────────────────────────────────────────────
    let add_dom_head_btn, add_dom_head_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-add-dom"),
        kui::ProIcon.Plus,
        kui::tr(ui, "Add domain", "添加域名"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    if add_dom_head_hit {
        st.adding_domain = true;
    }

    var domains_block = kui_ui::div(ui).mt(12.0);
    if st.values.dom_active_mask == 0 && !st.adding_domain {
        let empty_add_btn, empty_add_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-empty-add-dom"),
            kui::ProIcon.Plus,
            kui::tr(ui, "Add domain", "添加域名"),
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        if empty_add_hit { st.adding_domain = true; }
        domains_block = domains_block.child(
            kui_ui::div(ui)
                .py_pad(36.0)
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
                        .child(kui::pro_icon(ui, kui::ProIcon.Globe, 18.0, p.muted)),
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "No domains yet", "尚未配置企业域名")).mt(14.0).text_size(13.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Verify a company domain to unlock joining by domain and single sign-on.",
                            "验证公司邮箱域名即可解锁凭域名自动加入与单点登录。",
                        ),
                    )
                    .mt(4.0)
                    .text_size(12.5)
                    .text_color(p.muted)
                    .text_center(),
                )
                .child(kui_ui::div(ui).mt(16.0).child(empty_add_btn)),
        );
    } else {
        var dom_card = kui_ui::div(ui)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col();

        var d_shown: i64 = 0;
        var di: i64 = 0;
        while di < 3 {
            if ((st.values.dom_active_mask >> di) & 1) != 0 {
                let d_name: const u8[:] = if di == 0 { "acme.com" } else if di == 1 { "acme.io" } else { st.custom_domain };
                let verified = ((st.values.dom_verified_mask >> di) & 1) != 0;

                let rem_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "rem-dom"), di);
                if ui.was_clicked(rem_eid) {
                    st.values.dom_active_mask = st.values.dom_active_mask & ~(1 << di);
                    st.values.dom_verified_mask = st.values.dom_verified_mask & ~(1 << di);
                    enforce_domain_invariants(st.values);
                    st.toast_code = 4;
                }

                let badge = if verified {
                    kui_ui::div(ui)
                        .px_pad(7.0)
                        .py_pad(1.0)
                        .rounded_full()
                        .bg(p.green_soft)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Verified", "已验证")).text_size(11.5).font_medium().text_color(p.green_ink).whitespace_nowrap())
                } else {
                    kui_ui::div(ui)
                        .px_pad(7.0)
                        .py_pad(1.0)
                        .rounded_full()
                        .bg(p.chip)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Pending", "待验证")).text_size(11.5).font_medium().text_color(p.muted).whitespace_nowrap())
                };

                var right_acts = kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0);
                if !verified {
                    let ver_btn, ver_hit = kui::pro_btn(ui, str(st.id_str, "-ver-", di), kui::tr(ui, "Verify", "验证"), kui::ProBtnStyle.Secondary, 28.0);
                    if ver_hit {
                        st.values.dom_verified_mask = st.values.dom_verified_mask | (1 << di);
                        st.toast_code = 3;
                    }
                    right_acts = right_acts.child(ver_btn);
                }
                right_acts = right_acts.child(
                    kui_ui::div(ui)
                        .id_u64(rem_eid)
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
                        .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted)),
                );

                var drow = kui_ui::div(ui)
                    .min_h(52.0)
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
                                    .child(kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted)),
                            )
                            .child(kui_ui::text_el(ui, d_name).truncate().text_size(13.0).font_medium().text_color(p.strong))
                            .child(badge),
                    )
                    .child(right_acts);
                if d_shown > 0 { drow = drow.border_t_1().border_color(p.line); }
                dom_card = dom_card.child(drow);
                d_shown += 1;
            }
            di += 1;
        }

        if st.adding_domain {
            let dom_in_eid = kui_ui::eid_child(root_id, "domain-input");
            let dom_in = render_text_box(ui, dom_in_eid, st.domain_draft, "company.com");
            let cancel_d, cancel_d_hit = kui::pro_btn(ui, str(st.id_str, "-cancel-dom"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Secondary, 28.0);
            let add_d, add_d_hit = kui::pro_btn(ui, str(st.id_str, "-submit-dom"), kui::tr(ui, "Add", "添加"), kui::ProBtnStyle.Primary, 28.0);
            if cancel_d_hit {
                st.adding_domain = false;
                st.domain_draft = [];
            }
            if add_d_hit {
                if st.domain_draft.len >= 4 && has_dot(st.domain_draft) {
                    st.custom_domain = st.domain_draft;
                    st.values.dom_active_mask = st.values.dom_active_mask | (1 << 2);
                    st.values.dom_verified_mask = st.values.dom_verified_mask & ~(1 << 2);
                    st.adding_domain = false;
                    st.domain_draft = [];
                    st.toast_code = 2;
                } else {
                    st.toast_code = 1;
                }
            }
            var add_row = kui_ui::div(ui)
                .py_pad(10.0)
                .pl(16.0)
                .pr(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .max_w(320.0)
                        .h(32.0)
                        .px_pad(10.0)
                        .rounded(7.0)
                        .bg(input_surface)
                        .border_1()
                        .border_color(input_border)
                        .flex_row()
                        .items_center()
                        .child(dom_in),
                )
                .child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0).child(cancel_d).child(add_d));
            if d_shown > 0 { add_row = add_row.border_t_1().border_color(p.line); }
            dom_card = dom_card.child(add_row);
        }

        if has_pending_domain(st.values) {
            dom_card = dom_card.child(
                kui_ui::div(ui)
                    .pt(10.0)
                    .pb(12.0)
                    .px_pad(16.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_start()
                    .gap(8.0)
                    .child(kui_ui::div(ui).mt(2.0).flex_none().child(kui::pro_svg(ui, INFO_CIRCLE_SVG, 14.0, 24.0, p.faint)))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .flex_row()
                            .flex_wrap()
                            .items_center()
                            .gap(5.0)
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Add a TXT record", "在域名 DNS 中添加 TXT 记录")).text_size(12.5).text_color(p.muted))
                            .child(
                                kui_ui::div(ui)
                                    .px_pad(6.0)
                                    .py_pad(1.0)
                                    .rounded(5.0)
                                    .bg(p.chip)
                                    .child(kui_ui::text_el(ui, st.values.dns_verify_token).font_mono().text_size(11.5).text_color(p.ink).whitespace_nowrap()),
                            )
                            .child(kui_ui::text_el(ui, kui::tr(ui, "to the domain's DNS, then press Verify.", "，完成后点击“验证”。")).text_size(12.5).text_color(p.muted)),
                    ),
            );
        }

        domains_block = domains_block.child(dom_card);
    }

    let has_verified = has_verified_domain(st.values);
    let unlock_alpha: f32 = if has_verified { 1.0 } else { 0.5 };
    var join_val = st.values.join_by_domain && has_verified;
    let join_sw, join_tog = kui::pro_switch(ui, str(st.id_str, "-join-sw"), join_val, kui::tr(ui, "Join by domain", "凭域名自动加入"));
    if join_tog {
        if !has_verified {
            st.toast_code = 5;
        } else {
            st.values.join_by_domain = join_val;
            st.toast_code = if st.values.join_by_domain { 6 } else { 7 };
        }
    }
    let join_sub = if has_verified {
        kui::tr(ui, "Anyone with a verified address joins as a member without an invite", "拥有已验证域名邮箱的成员无需邀请即可自动加入工作区")
    } else {
        kui::tr(ui, "Verify a domain above to let members join without an invite", "请先在上方验证企业域名，以允许成员免邀请自动加入")
    };

    let joining_card = kui_ui::div(ui)
        .mt(8.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .min_h(60.0)
        .py_pad(10.0)
        .pl(16.0)
        .pr(12.0)
        .opacity(unlock_alpha)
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
                .child(kui_ui::text_el(ui, kui::tr(ui, "Join by domain", "凭域名自动加入")).text_size(13.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, join_sub).text_size(12.0).text_color(p.muted)),
        )
        .child(join_sw);

    // ── 2. Sign-in card ──────────────────────────────────────────────────────────
    var sso_val = st.values.sso_required && has_verified;
    let sso_sw, sso_tog = kui::pro_switch(ui, str(st.id_str, "-sso-sw"), sso_val, kui::tr(ui, "Require single sign-on (SAML)", "强制要求单点登录 (SAML)"));
    if sso_tog {
        if !has_verified {
            st.toast_code = 8;
        } else {
            st.values.sso_required = sso_val;
            st.toast_code = if st.values.sso_required { 9 } else { 10 };
        }
    }
    let sso_on = st.values.sso_required && has_verified;
    let sso_sub = if has_verified {
        kui::tr(ui, "Members at a verified domain sign in through your identity provider", "已验证域名下的成员必须通过企业身份提供商单点登录")
    } else {
        kui::tr(ui, "Verify a domain above to require SAML single sign-on", "请先在上方验证企业域名，再开启强制 SAML 单点登录")
    };

    let tfa_sw, tfa_tog = kui::pro_switch(ui, str(st.id_str, "-tfa-sw"), st.values.two_factor_required, kui::tr(ui, "Two-step verification", "两步验证"));
    if tfa_tog {
        st.toast_code = if st.values.two_factor_required { 11 } else { 12 };
    }

    let sess_eid = kui_ui::eid_child(root_id, "session-length-select");
    if ui.was_clicked(sess_eid) { st.session_menu_open = !st.session_menu_open; }
    let sess_trigger = kui_ui::div(ui)
        .id_u64(sess_eid)
        .role(kgpui::Role.ComboBox)
        .tab_index(0)
        .flex_none()
        .w(160.0)
        .h(32.0)
        .pl(10.0)
        .pr(8.0)
        .rounded(7.0)
        .bg(input_surface)
        .hover_bg(p.hover)
        .border_1()
        .border_color(if st.session_menu_open { p.line_strong } else { input_border })
        .flex_row()
        .items_center()
        .gap(8.0)
        .cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Clock, 15.0, p.muted))
        .child(kui_ui::text_el(ui, dur_label_tr(ui, st.values.session_length)).flex_1().min_w(0.0).truncate().text_size(13.0).text_color(p.ink).whitespace_nowrap())
        .child(kui::pro_icon(ui, if st.session_menu_open { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 14.0, p.muted));

    var signin_card = kui_ui::div(ui)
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
                .opacity(unlock_alpha)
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
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Require single sign-on (SAML)", "强制要求单点登录 (SAML)")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, sso_sub).text_size(12.0).text_color(p.muted)),
                )
                .child(sso_sw),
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
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Two-step verification", "两步验证")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(
                            kui_ui::text_el(
                                ui,
                                kui::tr(ui, "Everyone without SSO adds a code from an authenticator app", "未使用单点登录的成员需输入身份验证器动态验证码"),
                            )
                            .text_size(12.0)
                            .text_color(p.muted),
                        ),
                )
                .child(tfa_sw),
        );

    if st.values.two_factor_required {
        signin_card = signin_card.child(
            kui_ui::div(ui)
                .py_pad(8.0)
                .pl(16.0)
                .pr(12.0)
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
                    .min_w(0.0)
                    .text_size(12.0)
                    .text_color(p.muted),
                ),
        );
    }

    signin_card = signin_card.child(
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
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Session length", "会话有效期")).text_size(13.0).font_medium().text_color(p.strong))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "How long people stay signed in without activity", "成员在无操作状态下保持登录的时长")).text_size(12.0).text_color(p.muted)),
            )
            .child(sess_trigger),
    );

    if st.session_menu_open {
        var s_opts = kui_ui::div(ui)
            .px_pad(16.0)
            .py_pad(8.0)
            .border_t_1()
            .border_color(p.line)
            .bg(menu_bg)
            .flex_row()
            .flex_wrap()
            .items_center()
            .gap(6.0);
        var oi: i64 = 0;
        while oi < 4 {
            let opt_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "sess-opt"), oi);
            let dur = dur_from_i64(oi);
            if ui.was_clicked(opt_eid) {
                st.values.session_length = dur;
                st.session_menu_open = false;
                st.toast_code = 13;
            }
            let sel = dur_to_i64(st.values.session_length) == oi;
            var opt = kui_ui::div(ui)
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
                .child(kui_ui::text_el(ui, dur_label_tr(ui, dur)).text_size(12.5).text_color(if sel { p.ink } else { p.text }).whitespace_nowrap());
            if sel { opt = opt.child(kui::pro_svg(ui, CHECK_SVG, 13.0, 24.0, p.ink)); }
            s_opts = s_opts.child(opt);
            oi += 1;
        }
        signin_card = signin_card.child(s_opts);
    }

    // ── 3. Identity provider section (when SSO is on) ────────────────────────────
    var idp_holder = kui_ui::div(ui);
    if sso_on {
        let aud_eid = kui_ui::eid_child(root_id, "copy-aud");
        let acs_eid = kui_ui::eid_child(root_id, "copy-acs");
        if ui.was_clicked(aud_eid) { st.copied_field = 1; st.toast_code = 14; }
        if ui.was_clicked(acs_eid) { st.copied_field = 2; st.toast_code = 15; }
        let aud_copied = st.copied_field == 1;
        let acs_copied = st.copied_field == 2;

        let aud_btn = kui_ui::div(ui)
            .id_u64(aud_eid)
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
            .child(if aud_copied { kui::pro_svg(ui, CHECK_SVG, 14.0, 24.0, p.green_ink) } else { kui::pro_icon(ui, kui::ProIcon.Copy, 14.0, p.muted) })
            .child(kui_ui::text_el(ui, if aud_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy", "复制") }).text_size(12.5).font_medium().text_color(if aud_copied { p.green_ink } else { p.ink }).whitespace_nowrap());

        let acs_btn = kui_ui::div(ui)
            .id_u64(acs_eid)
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
            .child(if acs_copied { kui::pro_svg(ui, CHECK_SVG, 14.0, 24.0, p.green_ink) } else { kui::pro_icon(ui, kui::ProIcon.Copy, 14.0, p.muted) })
            .child(kui_ui::text_el(ui, if acs_copied { kui::tr(ui, "Copied", "已复制") } else { kui::tr(ui, "Copy", "复制") }).text_size(12.5).font_medium().text_color(if acs_copied { p.green_ink } else { p.ink }).whitespace_nowrap());

        let meta_in = render_text_box(ui, kui_ui::eid_child(root_id, "meta-url"), st.metadata_url, "https://idp.example.com/metadata");

        idp_holder = kui_ui::div(ui)
            .mt(28.0)
            .flex_col()
            .child(kui_ui::text_el(ui, kui::tr(ui, "Identity provider", "身份提供商 (IdP)")).text_size(14.0).font_medium().text_color(p.strong))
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
                .text_size(13.0)
                .text_color(p.muted),
            )
            .child(
                kui_ui::div(ui)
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
                            .gap(16.0)
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_col()
                                    .gap(2.0)
                                    .child(kui_ui::text_el(ui, "Audience URI").text_size(13.0).font_medium().text_color(p.strong))
                                    .child(kui_ui::text_el(ui, "SP entity ID").text_size(12.0).text_color(p.muted)),
                            )
                            .child(
                                kui_ui::div(ui)
                                    .flex_none()
                                    .flex_row()
                                    .items_center()
                                    .gap(8.0)
                                    .child(
                                        kui_ui::div(ui)
                                            .w(210.0)
                                            .h(32.0)
                                            .px_pad(10.0)
                                            .rounded(7.0)
                                            .bg(readonly_surface)
                                            .border_1()
                                            .border_color(readonly_border)
                                            .flex_row()
                                            .items_center()
                                            .overflow_hidden()
                                            .child(kui_ui::text_el(ui, st.values.audience_uri).truncate().text_size(12.5).text_color(p.ink).whitespace_nowrap()),
                                    )
                                    .child(aud_btn),
                            ),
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
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_col()
                                    .gap(2.0)
                                    .child(kui_ui::text_el(ui, "ACS URL").text_size(13.0).font_medium().text_color(p.strong))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Assertion consumer service", "断言消费服务地址")).text_size(12.0).text_color(p.muted)),
                            )
                            .child(
                                kui_ui::div(ui)
                                    .flex_none()
                                    .flex_row()
                                    .items_center()
                                    .gap(8.0)
                                    .child(
                                        kui_ui::div(ui)
                                            .w(210.0)
                                            .h(32.0)
                                            .px_pad(10.0)
                                            .rounded(7.0)
                                            .bg(readonly_surface)
                                            .border_1()
                                            .border_color(readonly_border)
                                            .flex_row()
                                            .items_center()
                                            .overflow_hidden()
                                            .child(kui_ui::text_el(ui, st.values.acs_url).truncate().text_size(12.5).text_color(p.ink).whitespace_nowrap()),
                                    )
                                    .child(acs_btn),
                            ),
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
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_col()
                                    .gap(2.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "Metadata URL", "元数据 URL")).text_size(13.0).font_medium().text_color(p.strong))
                                    .child(kui_ui::text_el(ui, kui::tr(ui, "From your identity provider", "由企业身份提供商提供")).text_size(12.0).text_color(p.muted)),
                            )
                            .child(
                                kui_ui::div(ui)
                                    .flex_none()
                                    .w(260.0)
                                    .h(32.0)
                                    .px_pad(10.0)
                                    .rounded(7.0)
                                    .bg(input_surface)
                                    .border_1()
                                    .border_color(input_border)
                                    .flex_row()
                                    .items_center()
                                    .child(meta_in),
                            ),
                    ),
            );
    }

    // ── 4. IP allowlist section ──────────────────────────────────────────────────
    let add_range_head_btn, add_range_head_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-add-range"),
        kui::ProIcon.Plus,
        kui::tr(ui, "Add range", "添加网段"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    if add_range_head_hit { st.adding_range = true; }

    var ranges_block = kui_ui::div(ui).mt(12.0);
    if st.values.range_active_mask == 0 && !st.adding_range {
        let emp_rng_btn, emp_rng_hit = kui::pro_btn_icon(
            ui,
            str(st.id_str, "-empty-add-range"),
            kui::ProIcon.Plus,
            kui::tr(ui, "Add range", "添加网段"),
            kui::ProBtnStyle.Secondary,
            28.0,
        );
        if emp_rng_hit { st.adding_range = true; }
        ranges_block = ranges_block.child(
            kui_ui::div(ui)
                .py_pad(36.0)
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
                        .child(kui::pro_icon(ui, kui::ProIcon.Shield, 18.0, p.muted)),
                )
                .child(kui_ui::text_el(ui, kui::tr(ui, "No IP ranges", "暂无 IP 白名单")).mt(14.0).text_size(13.0).font_medium().text_color(p.strong))
                .child(
                    kui_ui::text_el(
                        ui,
                        kui::tr(
                            ui,
                            "Every network can reach the workspace until you add a range.",
                            "在添加白名单网段之前，所有网络均可访问该工作区。",
                        ),
                    )
                    .mt(4.0)
                    .text_size(12.5)
                    .text_color(p.muted)
                    .text_center(),
                )
                .child(kui_ui::div(ui).mt(16.0).child(emp_rng_btn)),
        );
    } else {
        var rcard = kui_ui::div(ui)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col();

        var r_shown: i64 = 0;
        var ri: i64 = 0;
        while ri < 2 {
            if ((st.values.range_active_mask >> ri) & 1) != 0 {
                let cidr: const u8[:] = if ri == 0 { st.custom_range1 } else { st.custom_range2 };
                let rem_r_eid = kui_ui::eid_index(kui_ui::eid_child(root_id, "rem-rng"), ri);
                if ui.was_clicked(rem_r_eid) {
                    st.values.range_active_mask = st.values.range_active_mask & ~(1 << ri);
                    st.toast_code = 18;
                }
                var rrow = kui_ui::div(ui)
                    .min_h(52.0)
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
                                    .child(kui::pro_icon(ui, kui::ProIcon.Shield, 15.0, p.muted)),
                            )
                            .child(kui_ui::text_el(ui, cidr).font_mono().text_size(12.5).text_color(p.strong)),
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(rem_r_eid)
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
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 14.0, p.muted)),
                    );
                if r_shown > 0 { rrow = rrow.border_t_1().border_color(p.line); }
                rcard = rcard.child(rrow);
                r_shown += 1;
            }
            ri += 1;
        }

        if st.adding_range {
            let rng_in = render_text_box(ui, kui_ui::eid_child(root_id, "range-input"), st.range_draft, "203.0.113.0/24");
            let cancel_r, cancel_r_hit = kui::pro_btn(ui, str(st.id_str, "-cancel-rng"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Secondary, 28.0);
            let add_r, add_r_hit = kui::pro_btn(ui, str(st.id_str, "-submit-rng"), kui::tr(ui, "Add", "添加"), kui::ProBtnStyle.Primary, 28.0);
            if cancel_r_hit {
                st.adding_range = false;
                st.range_draft = [];
            }
            if add_r_hit {
                if st.range_draft.len >= 7 && has_dot(st.range_draft) {
                    if (st.values.range_active_mask & 1) == 0 {
                        st.custom_range1 = st.range_draft;
                        st.values.range_active_mask = st.values.range_active_mask | 1;
                    } else {
                        st.custom_range2 = st.range_draft;
                        st.values.range_active_mask = st.values.range_active_mask | 2;
                    }
                    st.adding_range = false;
                    st.range_draft = [];
                    st.toast_code = 17;
                } else {
                    st.toast_code = 16;
                }
            }
            var ar_row = kui_ui::div(ui)
                .py_pad(10.0)
                .pl(16.0)
                .pr(12.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(12.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .max_w(320.0)
                        .h(32.0)
                        .px_pad(10.0)
                        .rounded(7.0)
                        .bg(input_surface)
                        .border_1()
                        .border_color(input_border)
                        .flex_row()
                        .items_center()
                        .child(rng_in),
                )
                .child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(6.0).child(cancel_r).child(add_r));
            if r_shown > 0 { ar_row = ar_row.border_t_1().border_color(p.line); }
            rcard = rcard.child(ar_row);
        }

        ranges_block = ranges_block.child(rcard);
    }

    // ── 5. Danger zone section ───────────────────────────────────────────────────
    let so_trig_eid = kui_ui::eid_child(root_id, "sign-out-everyone-btn");
    if ui.was_clicked(so_trig_eid) { st.sign_out_confirm_open = !st.sign_out_confirm_open; }
    let sign_out_trigger = kui_ui::div(ui)
        .id_u64(so_trig_eid)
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
        .child(kui_ui::text_el(ui, kui::tr(ui, "Sign out everyone", "退出全部成员")).text_size(13.0).font_medium().text_color(p.red).whitespace_nowrap())
        .child(kui::pro_svg(ui, SIGN_OUT_SVG, 15.0, 24.0, p.red));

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
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Sign out everyone", "退出全部成员")).text_size(13.0).font_medium().text_color(p.strong))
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
                            .text_color(p.muted),
                        ),
                )
                .child(sign_out_trigger),
        );

    if st.sign_out_confirm_open {
        let cancel_so, cancel_so_hit = kui::pro_btn(ui, str(st.id_str, "-cancel-so"), kui::tr(ui, "Cancel", "取消"), kui::ProBtnStyle.Secondary, 28.0);
        if cancel_so_hit { st.sign_out_confirm_open = false; }
        let conf_so_eid = kui_ui::eid_child(root_id, "confirm-so-all");
        if ui.was_clicked(conf_so_eid) {
            st.sign_out_confirm_open = false;
            st.toast_code = 19;
        }
        let conf_so = kui_ui::div(ui)
            .id_u64(conf_so_eid)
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
            .child(kui_ui::text_el(ui, kui::tr(ui, "Sign out now", "确认退出")).text_size(12.5).font_medium().text_color(kui_ui::rgb(0xffffff)).whitespace_nowrap());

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
                            "Sign everyone out of this workspace right now? Running agents finish, and everyone signs in again.",
                            "确定立即退出工作区内所有成员吗？运行中的智能体将继续完成，所有浏览器与客户端需重新登录。",
                        ),
                    )
                    .flex_1()
                    .min_w(0.0)
                    .text_size(12.5)
                    .text_color(p.ink),
                )
                .child(kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0).child(cancel_so).child(conf_so)),
        );
    }

    // ── Security posture summary bar ─────────────────────────────────────────────
    var posture_score: i64 = 0;
    if has_verified { posture_score += 1; }
    if sso_on { posture_score += 1; }
    if st.values.two_factor_required { posture_score += 1; }
    if st.values.range_active_mask != 0 { posture_score += 1; }
    let posture_ratio: f32 = posture_score / 4.0;
    let posture_col = if posture_score >= 3 { p.green_ink } else { p.ink.opacity(0.65) };

    let posture_bar = kui_ui::div(ui)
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
                .min_w(0.0)
                .flex_row()
                .items_center()
                .gap(8.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Shield, 14.0, if posture_score >= 3 { p.green_ink } else { p.muted }))
                .child(
                    kui_ui::text_el(ui, str(kui::tr(ui, "Workspace security posture", "工作区安全防护等级"), ": ", posture_score, "/4"))
                        .truncate()
                        .text_size(12.0)
                        .text_color(p.muted),
                ),
        )
        .child(
            kui_ui::div(ui)
                .w(128.0)
                .flex_none()
                .child(kui::pro_spring_bar(ui, posture_ratio, posture_col, 4.0)),
        );

    let page = kui_ui::div(ui)
        .w_full()
        .max_w(760.0)
        .flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Security", "安全")).text_size(24.0).font_medium().text_color(p.strong))
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(ui, "Decide who can sign in to your workspace and how.", "管理谁可以登录你的工作区以及采用何种身份验证方式。"),
            )
            .mt(4.0)
            .text_size(13.0)
            .text_color(p.text),
        )
        .child(posture_bar)
        // Email domains + Joining
        .child(
            kui_ui::div(ui)
                .mt(28.0)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_end()
                        .justify_between()
                        .gap(20.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Email domains", "企业邮箱域名")).text_size(14.0).font_medium().text_color(p.strong))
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
                                    .text_size(13.0)
                                    .text_color(p.muted),
                                ),
                        )
                        .child(add_dom_head_btn),
                )
                .child(domains_block)
                .child(joining_card),
        )
        // Sign-in
        .child(
            kui_ui::div(ui)
                .mt(28.0)
                .flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Sign-in", "登录策略")).text_size(14.0).font_medium().text_color(p.strong))
                .child(signin_card),
        )
        // Identity provider
        .child(idp_holder)
        // IP allowlist
        .child(
            kui_ui::div(ui)
                .mt(28.0)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_end()
                        .justify_between()
                        .gap(20.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "IP allowlist", "IP 白名单")).text_size(14.0).font_medium().text_color(p.strong))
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
                                    .text_size(13.0)
                                    .text_color(p.muted),
                                ),
                        )
                        .child(add_range_head_btn),
                )
                .child(ranges_block),
        )
        // Danger zone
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
    let sid = kui_ui::eid_hash("demo:settings-security");
    let sid2 = kui_ui::eid_child(sid, "s2");
    let dd_id = kui_ui::eid_child(sid, "dd");
    let cd_id = kui_ui::eid_child(sid, "cd");
    let rd_id = kui_ui::eid_child(sid, "rd");
    let r1_id = kui_ui::eid_child(sid, "r1");
    let r2_id = kui_ui::eid_child(sid, "r2");
    let mu_id = kui_ui::eid_child(sid, "mu");

    var st = new("settings-security");
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            let v = r.int_val;
            st.values.dom_active_mask = (v >> 0) & 7;
            st.values.dom_verified_mask = (v >> 3) & 7;
            st.values.join_by_domain = ((v >> 6) & 1) != 0;
            st.values.sso_required = ((v >> 7) & 1) != 0;
            st.values.two_factor_required = ((v >> 8) & 1) != 0;
            st.values.session_length = dur_from_i64((v >> 9) & 3);
            st.values.range_active_mask = (v >> 11) & 3;
            st.adding_domain = ((v >> 13) & 1) != 0;
            st.adding_range = ((v >> 14) & 1) != 0;
            st.session_menu_open = ((v >> 15) & 1) != 0;
            st.copied_field = (v >> 16) & 3;
            st.sign_out_confirm_open = ((v >> 18) & 1) != 0;
            st.toast_code = (v >> 20) & 31;
            st.sidebar_open = !r.bool_val;
        }
    }
    {
        let r2 .= ui.state_of(sid2);
        if r2.initialized { st.active_nav = r2.int_val; }
    }
    st.domain_draft = ui.read_text_state(dd_id, "");
    st.custom_domain = ui.read_text_state(cd_id, "");
    st.range_draft = ui.read_text_state(rd_id, "");
    st.custom_range1 = ui.read_text_state(r1_id, "");
    st.custom_range2 = ui.read_text_state(r2_id, "");
    st.metadata_url = ui.read_text_state(mu_id, "https://acme.okta.com/app/exk4p2/sso/saml/metadata");

    let el = st.render(ui);

    ui.write_text_state(dd_id, st.domain_draft);
    ui.write_text_state(cd_id, st.custom_domain);
    ui.write_text_state(rd_id, st.range_draft);
    ui.write_text_state(r1_id, st.custom_range1);
    ui.write_text_state(r2_id, st.custom_range2);
    ui.write_text_state(mu_id, st.metadata_url);
    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        var v: i64 = (st.values.dom_active_mask & 7)
            | ((st.values.dom_verified_mask & 7) << 3)
            | (if st.values.join_by_domain { 1 << 6 } else { 0 })
            | (if st.values.sso_required { 1 << 7 } else { 0 })
            | (if st.values.two_factor_required { 1 << 8 } else { 0 })
            | ((dur_to_i64(st.values.session_length) & 3) << 9)
            | ((st.values.range_active_mask & 3) << 11)
            | (if st.adding_domain { 1 << 13 } else { 0 })
            | (if st.adding_range { 1 << 14 } else { 0 })
            | (if st.session_menu_open { 1 << 15 } else { 0 })
            | ((st.copied_field & 3) << 16)
            | (if st.sign_out_confirm_open { 1 << 18 } else { 0 })
            | ((st.toast_code & 31) << 20);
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
