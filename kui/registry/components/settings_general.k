// SettingsGeneral — Workspace general settings with icon upload, URL slug, company context,
// save/discard dirty controls, and verified workspace deletion guard inside AppShell.
// Faithful pure-K source-to-source port of KUI registry/src/components/settings_general.rs.

namespace kui_settings_general;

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

let MAX_CONTEXT_CHARS: i64 = 2000;

let EXPAND_SVG: const u8[:] = "<path d=\"M16.5 3h4.5v4.5M21 3l-6 6M7.5 21H3v-4.5M3 21l6-6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.7\"/>";
let COLLAPSE_SVG: const u8[:] = "<path d=\"M15 9h6M15 9V3M15 9l6-6M9 15H3M9 15v6M9 15l-6 6\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.7\"/>";

// Editable workspace configuration values managed by SettingsGeneralScreen.
struct WorkspaceValues {
    name: u8[..256] = [],
    slug: u8[..256] = [],
    context: u8[..256] = [],
    icon_preset: i64 = 0, // 0=none, 1=indigo, 2=emerald, 3=amber, 4=violet
}

// Account identity displayed at the bottom of the settings sidebar.
struct SettingsGeneralUser {
    name: const u8[:] = "Alex Morgan",
    email: const u8[:] = "alex@acme.com",
}

enum SettingsGeneralEvent {
    None,
    Save,
    Delete,
    Navigate,
}

struct State {
    id_str: const u8[:],
    loading: bool = false,
    saved: WorkspaceValues = WorkspaceValues {},
    draft: WorkspaceValues = WorkspaceValues {},
    user: SettingsGeneralUser = SettingsGeneralUser {},
    icon_cycle: i64 = 0,
    context_expanded: bool = false,
    delete_open: bool = false,
    delete_confirm_text: u8[..256] = [],
    toast_kind: i64 = 0, // 0=none, 1=saved, 2=icon_updated, 3=icon_removed, 4=deleted
    active_nav: i64 = 4, // 4=General in 9-item Settings nav
    sidebar_open: bool = true,
}

fn buf_from(s: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    let n = min(s.len, 256);
    if n > 0 { out.append(s[0..n]); }
    out
}

fn sanitize_slug(raw: const u8[:]) -> u8[..256] {
    var out: u8[..256] = [];
    var prev_dash = false;
    for b in raw {
        if (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') {
            if out.len < 256 { out.push(b); }
            prev_dash = false;
        } else if b >= 'A' && b <= 'Z' {
            if out.len < 256 { out.push(b + 32); }
            prev_dash = false;
        } else if (b == '-' || b == '_' || b == ' ' || b == '\t') && out.len > 0 && !prev_dash {
            if out.len < 256 { out.push('-'); }
            prev_dash = true;
        }
    }
    while out.len > 0 && out[out.len - 1] == '-' {
        out.resize(out.len - 1);
    }
    out
}

fn trim_non_empty(s: const u8[:]) -> bool {
    for b in s {
        if b != ' ' && b != '\t' && b != '\n' && b != '\r' { return true; }
    }
    false
}

fn values_equal(a: const WorkspaceValues&, b: const WorkspaceValues&) -> bool {
    a.name == b.name && a.slug == b.slug && a.context == b.context && a.icon_preset == b.icon_preset
}

fn format_char_count(n: i64) -> u8[>..] {
    if n < 1000 {
        return str(n);
    }
    let hi = n / 1000;
    let lo = n % 1000;
    if lo < 10 { return str(hi, ",00", lo); }
    if lo < 100 { return str(hi, ",0", lo); }
    str(hi, ",", lo)
}

fn first_upper_initial(name: const u8[:]) -> u8[..8] {
    var out: u8[..8] = [];
    for b in name {
        if b != ' ' && b != '\t' {
            if b >= 'a' && b <= 'z' { out.push(b - 32); }
            else if b < 0x80 { out.push(b); }
            else { out.push('A'); }
            return out;
        }
    }
    out.push('A');
    out
}

fn new(id: const u8[:] = "settings-general") -> State {
    let init_vals = WorkspaceValues {
        name: buf_from("Acme"),
        slug: buf_from("acme"),
        context: buf_from(""),
        icon_preset: 0,
    };
    State {
        id_str: id,
        loading: false,
        saved: init_vals,
        draft: init_vals,
        user: SettingsGeneralUser {},
        icon_cycle: 0,
        context_expanded: false,
        delete_open: false,
        delete_confirm_text: [],
        toast_kind: 0,
        active_nav: 4,
        sidebar_open: true,
    }
}

fn render_inline_field(
    ui: kui_ui::Ui&,
    eid: u64,
    buf: u8[..256]&,
    placeholder: const u8[:],
    multi: bool = false,
) -> kui_ui::El, kui::EditEvent {
    let p = kui::pro_palette();
    var ed = kui::Editor {
        id: eid,
        mode: if multi { kui::InputMode.Multi } else { kui::InputMode.Single },
        placeholder: placeholder,
        value: buf,
        cursor: buf.len,
        ..
    };
    let ev = ed.handle_input(ui);
    buf = ed.value;
    let focused = ui.is_focused(eid);
    let empty = buf.len == 0;
    let shown: const u8[:] = if empty { placeholder } else { buf };
    let tcol = if empty { p.faint } else { p.ink };

    var box = kui_ui::div(ui)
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
        .overflow_hidden();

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

    let name_eid = kui_ui::eid_child(base, "name-editor");
    let slug_eid = kui_ui::eid_child(base, "slug-editor");
    let ctx_eid = kui_ui::eid_child(base, "context-editor");
    let del_eid = kui_ui::eid_child(base, "delete-editor");
    let remove_icon_eid = kui_ui::eid_child(base, "remove-icon");
    let expand_ctx_eid = kui_ui::eid_child(base, "expand-context");
    let del_trigger_eid = kui_ui::eid_child(base, "delete-trigger");
    let confirm_del_eid = kui_ui::eid_child(base, "confirm-delete-btn");

    // Process interactive field inputs
    let name_el, name_ev = render_inline_field(ui, name_eid, st.draft.name, "Acme", false);
    let slug_el, slug_ev = render_inline_field(ui, slug_eid, st.draft.slug, "acme", false);
    let ctx_ph = kui::tr(
        ui,
        "E.g. We have three business units – Sales, Operations and Finance. Common terms: CRM (customer relationship management), SLA (service level agreement). Regional leads escalate to the COO.",
        "例如：公司下设商务、运营与财务三个业务部门。常用术语：CRM（客户关系管理）、SLA（服务等级协议）。区域负责人向 COO 汇报。",
    );
    let ctx_el, _ = render_inline_field(ui, ctx_eid, st.draft.context, ctx_ph, true);
    let ws_display: const u8[:] = if trim_non_empty(st.saved.name) { st.saved.name } else { "Acme" };
    let del_input_el, del_ev = render_inline_field(ui, del_eid, st.delete_confirm_text, ws_display, false);

    // Icon upload / remove buttons
    let upload_btn, upload_hit = kui::pro_btn_icon(
        ui,
        str(st.id_str, "-upload-icon"),
        kui::ProIcon.Upload,
        kui::tr(ui, "Upload", "上传"),
        kui::ProBtnStyle.Secondary,
        28.0,
    );
    if upload_hit {
        st.icon_cycle = (st.icon_cycle % 4) + 1;
        st.draft.icon_preset = st.icon_cycle;
        st.saved.icon_preset = st.icon_cycle;
        st.toast_kind = 2;
    }
    if ui.was_clicked(remove_icon_eid) && st.draft.icon_preset != 0 {
        st.draft.icon_preset = 0;
        st.saved.icon_preset = 0;
        st.toast_kind = 3;
    }
    if ui.was_clicked(expand_ctx_eid) {
        st.context_expanded = !st.context_expanded;
    }
    if ui.was_clicked(del_trigger_eid) {
        st.delete_open = !st.delete_open;
        if !st.delete_open { st.delete_confirm_text.resize(0); }
    }

    let clean_slug = sanitize_slug(st.draft.slug);
    let name_invalid = !trim_non_empty(st.draft.name);
    let slug_invalid = clean_slug.len == 0;
    let ctx_chars = st.draft.context.len;
    let ctx_over = ctx_chars > MAX_CONTEXT_CHARS;
    let can_save = !name_invalid && !slug_invalid && !ctx_over;
    let dirty = !st.loading && !values_equal(st.draft, st.saved);

    if (name_ev == kui::EditEvent.Submitted || slug_ev == kui::EditEvent.Submitted) && can_save && dirty {
        st.draft.slug = clean_slug;
        st.saved = st.draft;
        st.toast_kind = 1;
    }

    let can_delete = trim_non_empty(st.saved.name) && st.delete_confirm_text == st.saved.name;
    let cancel_del_btn, cancel_del_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-cancel-del"),
        kui::tr(ui, "Cancel", "取消"),
        kui::ProBtnStyle.Secondary,
        30.0,
    );
    if cancel_del_hit || (del_ev == kui::EditEvent.Cancelled && st.delete_open) {
        st.delete_open = false;
        st.delete_confirm_text.resize(0);
    }
    if (ui.was_clicked(confirm_del_eid) || del_ev == kui::EditEvent.Submitted) && can_delete {
        st.delete_open = false;
        st.delete_confirm_text.resize(0);
        st.toast_kind = 4;
    }

    // Dirty floating bar buttons
    let discard_btn, discard_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-discard"),
        kui::tr(ui, "Discard", "放弃"),
        kui::ProBtnStyle.Ghost,
        28.0,
    );
    let save_btn, save_hit = kui::pro_btn(
        ui,
        str(st.id_str, "-save"),
        kui::tr(ui, "Save changes", "保存更改"),
        kui::ProBtnStyle.Primary,
        28.0,
    );
    if discard_hit {
        st.draft = st.saved;
    }
    if save_hit && can_save && dirty {
        st.draft.slug = clean_slug;
        st.saved = st.draft;
        st.toast_kind = 1;
    }

    let input_surface = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let input_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) };

    // Workspace icon tile (36x36) matching ICON_PRESETS: indigo, emerald, amber, violet
    var tile_bg = if p.dark { kui_ui::rgb(0x2a2a2e) } else { kui_ui::rgb(0xffffff) };
    var tile_fg = p.ink;
    var tile_border = p.line_strong;
    if st.draft.icon_preset == 1 {
        tile_bg = p.blue.opacity(if p.dark { 0.24 } else { 0.14 });
        tile_fg = p.blue;
        tile_border = p.blue.opacity(0.36);
    } else if st.draft.icon_preset == 2 {
        tile_bg = p.green.opacity(if p.dark { 0.22 } else { 0.15 });
        tile_fg = p.green_ink;
        tile_border = p.green.opacity(0.36);
    } else if st.draft.icon_preset == 3 {
        tile_bg = p.amber.opacity(if p.dark { 0.22 } else { 0.16 });
        tile_fg = p.amber_ink;
        tile_border = p.amber.opacity(0.36);
    } else if st.draft.icon_preset == 4 {
        tile_bg = p.purple.opacity(if p.dark { 0.24 } else { 0.14 });
        tile_fg = p.purple;
        tile_border = p.purple.opacity(0.36);
    }

    let init_ch = first_upper_initial(st.draft.name);
    var icon_tile = kui_ui::div(ui)
        .relative().size(36.0).flex_none().rounded(10.0)
        .bg(tile_bg).border_1().border_color(tile_border)
        .flex_row().items_center().justify_center()
        .child(kui_ui::text_el(ui, init_ch).text_size(14.0).font_medium().text_color(tile_fg));
    if st.draft.icon_preset != 0 {
        icon_tile = icon_tile.child(
            kui_ui::div(ui)
                .id_u64(remove_icon_eid).role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Remove workspace icon", "移除工作区图标"))
                .tab_index(0).absolute().top(-4.0).right(-4.0).size(18.0).rounded_full()
                .bg(p.card).border_1().border_color(p.line_strong)
                .flex_row().items_center().justify_center().cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.0, p.muted))
        );
    }

    let field_w: f32 = if narrow { 210.0 } else { 260.0 };

    // Row 1: Workspace icon
    let row_icon = kui_ui::div(ui)
        .min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0)
        .flex_row().items_center().justify_between().gap(16.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace icon", "工作区图标")).text_size(13.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Square, PNG or JPEG, up to 512 KB", "正方形 PNG 或 JPEG，最大 512 KB")).text_size(12.0).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0)
                .child(icon_tile)
                .child(upload_btn)
        );

    // Row 2: Workspace name
    let name_bdr = if name_invalid { p.red.opacity(0.65) } else if ui.is_focused(name_eid) { p.focus } else { input_border };
    let row_name = kui_ui::div(ui)
        .min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(16.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace name", "工作区名称")).text_size(13.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Shown in the sidebar and in invites", "显示在侧边栏与邀请链接中")).text_size(12.0).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).w(field_w).flex_none().h(32.0).px_pad(10.0).rounded(7.0)
                .bg(input_surface).border_1().border_color(name_bdr)
                .flex_row().items_center().child(name_el)
        );

    // Row 3: Workspace URL
    let slug_bdr = if slug_invalid { p.red.opacity(0.65) } else if ui.is_focused(slug_eid) { p.focus } else { input_border };
    let row_slug = kui_ui::div(ui)
        .min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(16.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace URL", "工作区地址")).text_size(13.0).font_medium().text_color(p.strong))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Changing it breaks links people have saved", "修改后他人已收藏的链接将失效")).text_size(12.0).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).w(field_w).flex_none().h(32.0).px_pad(10.0).rounded(7.0)
                .bg(input_surface).border_1().border_color(slug_bdr)
                .flex_row().items_center().gap(0.0)
                .child(kui_ui::text_el(ui, "app.workspace.ai/").text_size(12.5).text_color(p.muted).whitespace_nowrap().flex_none())
                .child(slug_el)
        );

    let ws_card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "workspace-card"))
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "Workspace", "工作区"))
        .w_full().mt(18.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
        .flex_col()
        .child(row_icon)
        .child(row_name)
        .child(row_slug);

    // Section 2: Company context
    let ctx_bdr = if ctx_over { p.red.opacity(0.65) } else if ui.is_focused(ctx_eid) { p.focus } else { input_border };
    let ctx_h: f32 = if st.context_expanded { 164.0 } else { 78.0 };
    let exp_svg = if st.context_expanded { COLLAPSE_SVG } else { EXPAND_SVG };
    let exp_aria = if st.context_expanded { kui::tr(ui, "Less room", "收起输入框") } else { kui::tr(ui, "More room", "展开输入框") };
    let ctx_count_str = str(format_char_count(ctx_chars), " / 2,000");

    let ctx_section = kui_ui::div(ui)
        .w_full().mt(24.0).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Company context", "公司背景")).text_size(14.0).font_medium().text_color(p.strong))
        .child(
            kui_ui::text_el(
                ui,
                kui::tr(
                    ui,
                    "Added to every chat in this workspace, so the assistant already knows how your company works. Keep it short – it counts toward every message.",
                    "会自动附加到当前工作区的每次对话中，让助手了解你们的业务运作方式。请保持简短——它会计入每条消息的上下文。",
                ),
            ).text_size(12.5).text_color(p.muted).mt(2.0)
        )
        .child(
            kui_ui::div(ui).w_full().mt(10.0).flex_col().gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .relative().w_full().h(ctx_h).py_pad(8.0).pl(10.0).pr(36.0)
                        .rounded(8.0).bg(input_surface).border_1().border_color(ctx_bdr)
                        .flex_row().items_start()
                        .child(ctx_el)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(expand_ctx_eid).role(kgpui::Role.Button).aria_label(exp_aria).tab_index(0)
                                .absolute().top(5.0).right(5.0).size(26.0).rounded(5.0)
                                .flex_row().items_center().justify_center().cursor_pointer().hover_bg(p.hover)
                                .child(kui_ui::svg_el(ui, exp_svg, 15.0, 24.0, p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui).w_full().flex_row().items_start().justify_between().gap(12.0)
                        .child(
                            kui_ui::text_el(
                                ui,
                                if ctx_over {
                                    kui::tr(ui, "Company context is over the 2,000-character limit.", "公司背景已超出 2,000 字上限。")
                                } else {
                                    kui::tr(ui, "Two or three short paragraphs work best: what the company does, how it's organised and the terms people use. Leave out slogans and history.", "建议写两到三段简短说明：主营业务、组织架构及常用术语，无需口号与发展历史。")
                                },
                            ).flex_1().min_w(0.0).text_size(11.5).text_color(if ctx_over { p.red_ink } else { p.muted })
                        )
                        .child(
                            kui_ui::text_el(ui, ctx_count_str)
                                .flex_none().text_size(11.5).font_mono()
                                .text_color(if ctx_over { p.red } else if ctx_chars == MAX_CONTEXT_CHARS { p.muted } else { p.faint })
                                .whitespace_nowrap()
                        )
                )
        );

    // Section 3: Danger zone
    let danger_sub = if ui.chinese {
        str(ws_display, " 的全部对话、文件与智能体将对所有成员不可恢复删除。")
    } else {
        str("All chats, files and agents of ", ws_display, " go for good, for every member.")
    };

    let danger_trigger = kui_ui::div(ui)
        .id_u64(del_trigger_eid).role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "Delete workspace", "删除工作区")).tab_index(0)
        .h(30.0).pl(10.0).pr(12.0).flex_none().rounded(8.0)
        .border_1().border_color(p.red.opacity(0.35)).hover_bg(p.red.opacity(0.08))
        .flex_row().items_center().justify_center().gap(6.0).cursor_pointer()
        .child(kui::pro_icon(ui, kui::ProIcon.Trash, 14.0, p.red))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Delete workspace", "删除工作区")).text_size(12.5).font_medium().text_color(p.red).whitespace_nowrap());

    var danger_card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "danger-card"))
        .role(kgpui::Role.Region).aria_label(kui::tr(ui, "Danger zone", "危险操作"))
        .w_full().mt(10.0).rounded(12.0).bg(p.card).border_1().border_color(p.line)
        .flex_col()
        .child(
            kui_ui::div(ui)
                .min_h(56.0).py_pad(10.0).pl(16.0).pr(12.0)
                .flex_row().items_center().justify_between().gap(16.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Delete workspace", "删除工作区")).text_size(13.0).font_medium().text_color(p.strong))
                        .child(kui_ui::text_el(ui, danger_sub).text_size(12.0).text_color(p.muted))
                )
                .child(danger_trigger)
        );

    if st.delete_open {
        let solid_red = kui_ui::rgb(0xf04438);
        let solid_red_hover = kui_ui::rgb(0xc4320a);
        let del_bdr = if ui.is_focused(del_eid) { p.focus } else { input_border };
        let confirm_lbl = str(kui::tr(ui, "Delete ", "删除 "), ws_display);
        var confirm_btn = kui_ui::div(ui)
            .id_u64(confirm_del_eid).role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Confirm delete workspace", "确认不可恢复删除工作区"))
            .tab_index(if can_delete { 0 } else { -1 })
            .h(30.0).px_pad(12.0).flex_none().rounded(8.0).bg(solid_red)
            .flex_row().items_center().justify_center().gap(6.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Trash, 14.0, kgpui::white()))
            .child(kui_ui::text_el(ui, confirm_lbl).text_size(12.5).font_medium().text_color(kgpui::white()).whitespace_nowrap());
        if can_delete {
            confirm_btn = confirm_btn.cursor_pointer().hover_bg(solid_red_hover);
        } else {
            confirm_btn = confirm_btn.opacity(0.40);
        }

        danger_card = danger_card.child(
            kui_ui::div(ui)
                .w_full().pt(12.0).pb(14.0).pl(16.0).pr(12.0).border_t_1().border_color(p.line)
                .flex_row().items_end().justify_between().gap(14.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(6.0)
                        .child(
                            kui_ui::div(ui).flex_row().items_center().gap(4.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Type", "输入")).text_size(12.0).text_color(p.muted))
                                .child(kui_ui::text_el(ui, ws_display).text_size(12.0).font_semibold().text_color(p.ink))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "to confirm", "以确认删除")).text_size(12.0).text_color(p.muted))
                        )
                        .child(
                            kui_ui::div(ui).w(240.0).h(32.0).px_pad(10.0).rounded(7.0)
                                .bg(input_surface).border_1().border_color(del_bdr)
                                .flex_row().items_center().child(del_input_el)
                        )
                )
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0)
                        .child(cancel_del_btn)
                        .child(confirm_btn)
                )
        );
    }

    let danger_section = kui_ui::div(ui)
        .w_full().mt(24.0).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Danger zone", "危险操作")).text_size(14.0).font_medium().text_color(p.strong))
        .child(danger_card);

    let scroll_col = kui_ui::div(ui)
        .w_full().max_w(720.0).flex_col()
        .child(kui_ui::text_el(ui, kui::tr(ui, "General", "常规")).text_size(22.0).font_medium().text_color(p.strong))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Set up the basics of your workspace.", "设置工作区的基础信息。")).text_size(13.0).text_color(p.text).mt(3.0))
        .child(ws_card)
        .child(ctx_section)
        .child(danger_section);

    var page = kui_ui::div(ui)
        .relative().size_full().bg(p.panel).overflow_hidden()
        .child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "scroll"))
                .size_full().overflow_y_scroll()
                .pt(24.0).pb(if dirty { 76.0 } else { 32.0 }).px_pad(if narrow { 18.0 } else { 28.0 })
                .flex_col().items_center()
                .child(scroll_col)
        );

    if dirty {
        var save_wrap = kui_ui::div(ui).flex_none().child(save_btn);
        if !can_save { save_wrap = save_wrap.opacity(0.45); }
        page = page.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(base, "dirty-bar"))
                .role(kgpui::Role.Region).aria_label(kui::tr(ui, "Unsaved changes", "未保存更改"))
                .absolute().bottom(14.0).left(0.0).right(0.0)
                .flex_row().justify_center().px_pad(16.0)
                .child(
                    kui_ui::div(ui)
                        .h(42.0).pl(14.0).pr(8.0).rounded(11.0).bg(p.card)
                        .border_1().border_color(p.line_strong).shadow_lg()
                        .flex_row().items_center().gap(12.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Unsaved changes", "有未保存的更改")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::div(ui).flex_row().items_center().gap(6.0).child(discard_btn).child(save_wrap))
                )
        );
    }

    if st.toast_kind != 0 {
        let toast_msg = if st.toast_kind == 1 {
            kui::tr(ui, "Changes saved", "更改已保存")
        } else if st.toast_kind == 2 {
            kui::tr(ui, "Workspace icon updated", "工作区图标已更新")
        } else if st.toast_kind == 3 {
            kui::tr(ui, "Workspace icon removed", "已移除工作区图标")
        } else {
            kui::tr(ui, "Workspace scheduled for deletion", "已确认删除工作区")
        };
        let toast_col = if st.toast_kind == 4 { p.red } else { p.green };
        page = page.child(
            kui_ui::div(ui).absolute().top(12.0).right(14.0)
                .child(kui::pro_toast_banner(ui, toast_msg, toast_col))
        );
    }

    let navs = settings_nav_items(ui);
    let shell, _ = kui::render_app_shell(ui, str(st.id_str, "-shell"), ws_display, navs, st.active_nav, st.sidebar_open, page, false);
    shell
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:settings-general");
    let sid_name_s = kui_ui::eid_child(sid, "saved-name");
    let sid_slug_s = kui_ui::eid_child(sid, "saved-slug");
    let sid_ctx_s = kui_ui::eid_child(sid, "saved-ctx");
    let sid_name_d = kui_ui::eid_child(sid, "draft-name");
    let sid_slug_d = kui_ui::eid_child(sid, "draft-slug");
    let sid_ctx_d = kui_ui::eid_child(sid, "draft-ctx");
    let sid_del_d = kui_ui::eid_child(sid, "del-confirm");

    var bits: i64 = 0;
    var side_closed = false;
    {
        let r .= ui.state_of(sid);
        bits = r.int_val;
        side_closed = r.bool_val;
    }

    var st = State {
        id_str: "settings-general",
        loading: false,
        saved: WorkspaceValues {
            name: ui.read_text_state(sid_name_s, "Acme"),
            slug: ui.read_text_state(sid_slug_s, "acme"),
            context: ui.read_text_state(sid_ctx_s, ""),
            icon_preset: bits & 7,
        },
        draft: WorkspaceValues {
            name: ui.read_text_state(sid_name_d, "Acme"),
            slug: ui.read_text_state(sid_slug_d, "acme"),
            context: ui.read_text_state(sid_ctx_d, ""),
            icon_preset: bits & 7,
        },
        user: SettingsGeneralUser {},
        icon_cycle: (bits >> 3) & 7,
        context_expanded: ((bits >> 6) & 1) != 0,
        delete_open: ((bits >> 7) & 1) != 0,
        delete_confirm_text: ui.read_text_state(sid_del_d, ""),
        toast_kind: (bits >> 8) & 7,
        active_nav: 4,
        sidebar_open: !side_closed,
    };

    let el = st.render(ui);

    ui.write_text_state(sid_name_s, st.saved.name);
    ui.write_text_state(sid_slug_s, st.saved.slug);
    ui.write_text_state(sid_ctx_s, st.saved.context);
    ui.write_text_state(sid_name_d, st.draft.name);
    ui.write_text_state(sid_slug_d, st.draft.slug);
    ui.write_text_state(sid_ctx_d, st.draft.context);
    ui.write_text_state(sid_del_d, st.delete_confirm_text);
    {
        let rw .= ui.state_of(sid);
        rw.int_val = (st.saved.icon_preset & 7)
            | ((st.icon_cycle & 7) << 3)
            | (if st.context_expanded { 1 << 6 } else { 0 })
            | (if st.delete_open { 1 << 7 } else { 0 })
            | ((st.toast_kind & 7) << 8);
        rw.bool_val = !st.sidebar_open;
    }
    el
}
