// IntegrationPicker — Two-pane command-menu integrations picker with Workspace & Personal OAuth tiles.
// Source-to-source pure-K port of upstream KUI:
//   - registry/src/components/integration_picker.rs
//   - apps/story/src/extra_story/affect_pro.rs

namespace kui_integration_picker;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import primitives.kense_mark;
import primitives.editor;
import components.pro_chrome;

let ICON_BACK: const u8[:] = "<path d=\"M10 3.5 5.5 8l4.5 4.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_SYNC: const u8[:] = "<path d=\"M2.5 6h10.5M10.5 3.5 13 6l-2.5 2.5M13.5 10H3M5.5 7.5 3 10l2.5 2.5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_CHEVRON_R: const u8[:] = "<path d=\"M6.5 4 10.5 8l-4 4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";
let ICON_RETURN_16: const u8[:] = "<path d=\"M12.5 3.5v4a2 2 0 0 1-2 2H4m0 0 2.8-2.8M4 9.5l2.8 2.8\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.4\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>";

enum ConnectionTarget {
    Workspace,
    Personal,
}

fn target_title(t: ConnectionTarget, ui: const kui_ui::Ui&) -> const u8[:] {
    match t {
        Workspace => kui::tr(ui, "Workspace", "团队工作区"),
        Personal => kui::tr(ui, "Personal", "个人账号"),
    }
}

fn target_subtitle(t: ConnectionTarget, ui: const kui_ui::Ui&) -> const u8[:] {
    match t {
        Workspace => kui::tr(ui, "Shared with workspace", "全员共享授权"),
        Personal => kui::tr(ui, "Only visible to you", "仅对你本人可见"),
    }
}

struct PickerService {
    id: const u8[:],
    name: const u8[:],
    app_mark: const u8[:],
    domain: const u8[:],
    category: const u8[:],
    description: const u8[:],
    workspace_scopes: const u8[:],
    personal_scopes: const u8[:],
    cap1: const u8[:],
    cap2: const u8[:],
    workspace_connected: bool = false,
    personal_connected: bool = false,
}

enum IntegrationPickerEvent {
    None,
    Selected,
    ConnectionToggled,
    Explore,
    Back,
    Closed,
}

struct IntegrationPicker {
    id: const u8[:] = "integration-picker",
    app_name: const u8[:] = "Kense",
    ws_conn: bool[10] = [true, true, true, false, false, false, false, false, false, false],
    ps_conn: bool[10] = [true, false, false, false, false, false, false, false, false, false],
    selected_idx: i64 = 0,
    show_back: bool = true,
    editor: kui::Editor = kui::Editor { id: 0, .. },
    started_at: f64 = 0.0,
    loading: bool = false,
    empty: bool = false,
    initialized: bool = false,
}

fn to_ascii_lower(b: u8) -> u8 {
    if b >= 65 && b <= 90 { b + 32 } else { b }
}

fn to_ascii_upper_into(src: const u8[:], out: u8[>..]&) {
    for i in 0..src.len {
        let ch = src[i];
        if ch >= 97 && ch <= 122 { out.push(ch - 32); } else { out.push(ch); }
    }
}

fn trim_spaces(s: const u8[:]) -> const u8[:] {
    var lo: i64 = 0;
    var hi: i64 = s.len;
    while lo < hi && (s[lo] == 32 || s[lo] == 9) { lo += 1; }
    while hi > lo && (s[hi - 1] == 32 || s[hi - 1] == 9) { hi -= 1; }
    s[lo..hi]
}

fn contains_ci_str(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if to_ascii_lower(hay[i + j]) != to_ascii_lower(needle[j]) {
                ok = false;
                break;
            }
        }
        if ok { return true; }
    }
    false
}

fn render_kbd(ui: kui_ui::Ui&, label: const u8[:], p: const kui::ProPalette&) -> kui_ui::El {
    let is_ret = label == "↵";
    var box = kui_ui::div(ui)
        .min_w(20.0)
        .h(20.0)
        .px_pad(5.0)
        .flex_none()
        .rounded(5.0)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .items_center()
        .justify_center();
    if is_ret {
        box = box.child(kui_ui::svg_el(ui, ICON_RETURN_16, 11.0, 16.0, p.muted));
    } else {
        box = box.child(kui_ui::text_el(ui, label).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap());
    }
    box
}

fn render_service_tile(ui: kui_ui::Ui&, app_mark: const u8[:], size_px: f32, p: const kui::ProPalette&) -> kui_ui::El {
    if contains_ci_str(app_mark, "calendar") {
        let r = max(5.0, min(8.0, size_px * 0.25));
        let bdr = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.09) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.065) };
        return kui_ui::div(ui)
            .size(size_px)
            .flex_none()
            .rounded(r)
            .bg(p.logo_tile)
            .border_1()
            .border_color(bdr)
            .flex_row()
            .items_center()
            .justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Calendar, max(12.0, size_px * 0.52), p.blue));
    }
    kui::pro_app_tile(ui, app_mark, size_px)
}

fn build_rings_canvas(
    ui: kui_ui::Ui&,
    w_px: f32,
    h_px: f32,
    is_conn: bool,
    reduced: bool,
    elapsed: f32,
    ring_stroke: kgpui::Hsla,
    accent_col: kgpui::Hsla,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = w_px * 0.5;
    let cy = h_px * 0.5;
    let diams: f32[3] = [90.0, 146.0, 202.0];
    for di in 0..3 {
        pb.reset();
        pb.add_circle(cx, cy, diams[di] * 0.5, 40);
        pb.stroke_into(dl, 1.0, ring_stroke, true);
    }
    if is_conn && !reduced {
        let raw_u = elapsed / 2.8;
        let u = raw_u - floor(raw_u);
        let inv = 1.0 - u;
        let sc = 0.9 + 1.7 * (1.0 - inv * inv);
        let alpha = 0.48 * inv;
        let r = 45.0 * sc;
        pb.reset();
        pb.add_circle(cx, cy, r, 44);
        pb.stroke_into(dl, 1.2, accent_col.opacity(alpha), true);
    }
    kui_ui::canvas_el(ui, w_px, h_px, dl.vertices)
}

fn build_default_services(ui: const kui_ui::Ui&, st: const IntegrationPicker&) -> PickerService[10] {
    [
        PickerService {
            id: "linear",
            name: "Linear",
            app_mark: "linear",
            domain: "linear.app",
            category: kui::tr(ui, "Project management", "项目管理"),
            description: kui::tr(ui,
                "Turn requests from chat into issues and keep their status in sync both ways.",
                "将对话中的需求直接转为工作项，并双向实时同步状态流转。",
            ),
            workspace_scopes: "issues:write · webhooks:read",
            personal_scopes: "assigned:read · comments:write",
            cap1: kui::tr(ui, "Create prioritized issues directly from threads", "从消息一键创建带优先级的 Issue"),
            cap2: kui::tr(ui, "Sync status transitions and assignees two-way", "PR 合并后自动推进状态并回写线程"),
            workspace_connected: st.ws_conn[0],
            personal_connected: st.ps_conn[0],
        },
        PickerService {
            id: "slack",
            name: "Slack",
            app_mark: "slack",
            domain: "slack.com",
            category: kui::tr(ui, "Team messaging", "团队沟通"),
            description: kui::tr(ui,
                "Route alerts into project channels and approve agent actions inline.",
                "在项目频道接收关键事件推送，并直接通过快捷按钮完成审批。",
            ),
            workspace_scopes: "channels:history · chat:write",
            personal_scopes: "dm:write · reminders:write",
            cap1: kui::tr(ui, "Post structured release and incident digests", "订阅指定频道并自动提炼每日摘要"),
            cap2: kui::tr(ui, "Deliver personal @mention nudges via direct message", "个人提及与待办实时私信提醒"),
            workspace_connected: st.ws_conn[1],
            personal_connected: st.ps_conn[1],
        },
        PickerService {
            id: "github",
            name: "GitHub",
            app_mark: "github",
            domain: "github.com",
            category: kui::tr(ui, "Source control", "代码托管"),
            description: kui::tr(ui,
                "Link pull requests, CI check runs, and commit diffs next to every task.",
                "关联仓库提交、Pull Request 检查结果与部署流水线状态。",
            ),
            workspace_scopes: "repo:status · pull_requests:read",
            personal_scopes: "notifications · gist:write",
            cap1: kui::tr(ui, "Unfurl PR checks, reviewers, and branch status", "自动解析 PR 变更影响面与构建日志"),
            cap2: kui::tr(ui, "Auto-close linked tasks when pull requests merge", "行内引用提交记录与分支对比"),
            workspace_connected: st.ws_conn[2],
            personal_connected: st.ps_conn[2],
        },
        PickerService {
            id: "notion",
            name: "Notion",
            app_mark: "notion",
            domain: "notion.so",
            category: kui::tr(ui, "Docs & wiki", "知识库与文档"),
            description: kui::tr(ui,
                "Search workspace specs and databases so answers cite current docs.",
                "检索团队 Wiki 页面与数据库条目，保持技术方案上下文同步。",
            ),
            workspace_scopes: "pages:read · databases:query",
            personal_scopes: "drafts:write · search",
            cap1: kui::tr(ui, "Index product specs and meeting notes live", "实时索引规格说明与会议纪要"),
            cap2: kui::tr(ui, "Export thread summaries into clean Notion pages", "将整理后的结论导出为新页面"),
            workspace_connected: st.ws_conn[3],
            personal_connected: st.ps_conn[3],
        },
        PickerService {
            id: "stripe",
            name: "Stripe",
            app_mark: "stripe",
            domain: "stripe.com",
            category: kui::tr(ui, "Payments & billing", "支付与订阅"),
            description: kui::tr(ui,
                "Surface subscription tier, invoice health, and MRR beside customer threads.",
                "在客户上下文旁查看订阅层级、账单状态与最近退款记录。",
            ),
            workspace_scopes: "customers:read · invoices:read",
            personal_scopes: "alerts:read",
            cap1: kui::tr(ui, "Match accounts by domain for live plan context", "自动匹配客户邮箱展示 MRR 与续费日期"),
            cap2: kui::tr(ui, "Flag failed renewals and disputed charges early", "付款失败与争议工单即时预警"),
            workspace_connected: st.ws_conn[4],
            personal_connected: st.ps_conn[4],
        },
        PickerService {
            id: "figma",
            name: "Figma",
            app_mark: "figma",
            domain: "figma.com",
            category: kui::tr(ui, "Design", "界面设计"),
            description: kui::tr(ui,
                "Embed live frame previews and keep design review comments synchronized.",
                "展开画板实时缩略图，并在任务旁同步设计评论变更。",
            ),
            workspace_scopes: "files:read · webhooks:manage",
            personal_scopes: "comments:write",
            cap1: kui::tr(ui, "Render crisp frame thumbnails on link paste", "粘贴链接自动生成高清画板预览"),
            cap2: kui::tr(ui, "Notify engineers when inspected components change", "设计稿版本更新时通知负责研发"),
            workspace_connected: st.ws_conn[5],
            personal_connected: st.ps_conn[5],
        },
        PickerService {
            id: "hubspot",
            name: "HubSpot",
            app_mark: "hubspot",
            domain: "hubspot.com",
            category: kui::tr(ui, "CRM", "客户关系管理"),
            description: kui::tr(ui,
                "Keep deal stages, account owners, and call notes aligned without tab-switching.",
                "同步商机阶段、联系人画像与最近跟进记录。",
            ),
            workspace_scopes: "crm.deals:read · contacts:write",
            personal_scopes: "tasks:write",
            cap1: kui::tr(ui, "Log call recaps onto the right deal timeline", "通话结束后自动补全跟进纪要"),
            cap2: kui::tr(ui, "Prioritize inbound threads by ARR and stage", "按商机金额筛选高优客户请求"),
            workspace_connected: st.ws_conn[6],
            personal_connected: st.ps_conn[6],
        },
        PickerService {
            id: "google-calendar",
            name: "Google Calendar",
            app_mark: "google calendar",
            domain: "calendar.google.com",
            category: kui::tr(ui, "Scheduling", "日程协作"),
            description: kui::tr(ui,
                "Check team availability across time zones and attach prep briefs to invites.",
                "读取参会人空闲时段并自动附带议程文档链接。",
            ),
            workspace_scopes: "calendars.freebusy · rooms:read",
            personal_scopes: "events:write · availability",
            cap1: kui::tr(ui, "Propose conflict-free slots in one click", "跨时区推荐最佳评审会议窗口"),
            cap2: kui::tr(ui, "Attach context docs ten minutes before kickoff", "会前十分钟推送背景资料卡片"),
            workspace_connected: st.ws_conn[7],
            personal_connected: st.ps_conn[7],
        },
        PickerService {
            id: "vercel",
            name: "Vercel",
            app_mark: "vercel",
            domain: "vercel.com",
            category: kui::tr(ui, "Deployments", "前端部署"),
            description: kui::tr(ui,
                "Inspect preview URLs, build durations, and edge logs from the command bar.",
                "追踪预览环境构建进度、边缘函数日志与线上回滚。",
            ),
            workspace_scopes: "deployments:read · logs:read",
            personal_scopes: "previews:comment",
            cap1: kui::tr(ui, "Open branch preview deployments immediately", "每个分支自动挂载可点击预览地址"),
            cap2: kui::tr(ui, "Surface failing build traces inline", "构建报错时直接定位首条异常堆栈"),
            workspace_connected: st.ws_conn[8],
            personal_connected: st.ps_conn[8],
        },
        PickerService {
            id: "supabase",
            name: "Supabase",
            app_mark: "supabase",
            domain: "supabase.com",
            category: kui::tr(ui, "Database & auth", "数据库与鉴权"),
            description: kui::tr(ui,
                "Inspect table schemas, row-level security policies, and query health safely.",
                "安全只读检索表结构、RLS 策略与慢查询指标。",
            ),
            workspace_scopes: "schema:read · metrics:read",
            personal_scopes: "sql_snippets:read",
            cap1: kui::tr(ui, "Ground SQL helpers in live table definitions", "根据真实表结构生成类型安全查询"),
            cap2: kui::tr(ui, "Track migration history and pool saturation", "监控连接池水位与迁移执行状态"),
            workspace_connected: st.ws_conn[9],
            personal_connected: st.ps_conn[9],
        },
    ]
}

fn render_scope_tile(
    ui: kui_ui::Ui&,
    base: u64,
    svc_idx: i64,
    svc_name: const u8[:],
    target: ConnectionTarget,
    connected: bool&,
    scopes: const u8[:],
    lead_ic: kui::ProIcon,
    p: const kui::ProPalette&,
    soft_surface: kgpui::Hsla,
    accent_col: kgpui::Hsla,
    rm: bool,
) -> kui_ui::El {
    let is_ws = target == ConnectionTarget.Workspace;
    let key_suffix = if is_ws { "ws" } else { "ps" };
    let sw_eid = kui_ui::eid_index(kui_ui::eid_child(base, if is_ws { "sw-ws" } else { "sw-ps" }), svc_idx);
    let act_eid = kui_ui::eid_index(kui_ui::eid_child(base, if is_ws { "act-ws" } else { "act-ps" }), svc_idx);
    let sp_eid = kui_ui::eid_index(kui_ui::eid_child(base, if is_ws { "tile-sp-ws" } else { "tile-sp-ps" }), svc_idx);

    if ui.was_clicked(sw_eid) || ui.was_clicked(act_eid) {
        connected = !connected;
    }

    let tgt_f: f32 = if connected { 1.0 } else { 0.0 };
    var conn_amt = tgt_f;
    var anim = false;
    {
        let ss .= ui.state_of(sp_eid);
        if !ss.initialized {
            ss.primary_slide.reset(tgt_f);
            ss.initialized = true;
        } else {
            ss.primary_slide.duration(tgt_f, 0.22, rm);
        }
        let v, a = ss.primary_slide.value(rm);
        conn_amt = kui_ui::clamp01(v);
        anim = a;
    }
    if anim { ui.request_animation_frame(); }

    let active_bg = if p.dark {
        kgpui::hsla(210.0 / 360.0, 0.85, 0.60, 0.025 + 0.055 * conn_amt)
    } else {
        kgpui::hsla(212.0 / 360.0, 0.90, 0.48, 0.018 + 0.032 * conn_amt)
    };
    let tile_bg = if conn_amt > 0.01 { active_bg } else { soft_surface };
    let tile_border = if conn_amt > 0.01 { accent_col.opacity(0.10 + 0.24 * conn_amt) } else { p.line };

    let title_s = target_title(target, ui);
    let sub_s = target_subtitle(target, ui);
    let status_lbl = if connected {
        kui::tr(ui, "Connected", "已连接")
    } else {
        kui::tr(ui, "Not connected", "未连接")
    };
    let btn_lbl = if connected {
        kui::tr(ui, "Disconnect", "断开连接")
    } else {
        kui::tr(ui, "Connect", "立即连接")
    };

    var sw_aria: u8[>..] = [];
    sw_aria.append(title_s);
    sw_aria.append(" ");
    sw_aria.append(svc_name);

    // Capsule switch (34x20)
    let off_track = if p.dark { kui_ui::rgb(0x3a3a3f) } else { kui_ui::rgb(0xe2e2e2) };
    let track_bg = kui::pro_mix_color(off_track, p.primary, conn_amt);
    let thumb_bg = kui::pro_mix_color(kgpui::white(), p.on_primary, conn_amt);
    let thumb_x = 2.0 + conn_amt * 14.0;
    let sw_el = kui_ui::div(ui)
        .id_u64(sw_eid)
        .role(kgpui::Role.Switch)
        .aria_label(sw_aria)
        .tab_index(0)
        .checked(connected)
        .relative()
        .flex_none()
        .w(34.0)
        .h(20.0)
        .rounded_full()
        .bg(track_bg)
        .cursor_pointer()
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(thumb_x)
                .top(2.0)
                .size(16.0)
                .rounded_full()
                .bg(thumb_bg)
        );

    let btn_bg = if connected { p.card } else { p.primary };
    let btn_hov = if connected {
        p.hover
    } else if p.dark {
        kgpui::hsla(0.0, 0.0, 1.0, 0.88)
    } else {
        kgpui::hsla(0.0, 0.0, 0.0, 0.84)
    };
    let btn_fg = if connected { p.text } else { p.on_primary };
    var act_btn = kui_ui::div(ui)
        .id_u64(act_eid)
        .role(kgpui::Role.Button)
        .aria_label(btn_lbl)
        .tab_index(0)
        .h(22.0)
        .px_pad(8.0)
        .flex_none()
        .rounded(5.0)
        .bg(btn_bg)
        .hover_bg(btn_hov)
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .child(kui_ui::text_el(ui, btn_lbl).text_size(11.0).font_medium().text_color(btn_fg).whitespace_nowrap());
    if connected {
        act_btn = act_btn.border_1().border_color(p.line_strong);
    }

    var status_row = kui_ui::div(ui).flex_row().items_center().gap(4.0).min_w(0.0);
    if connected {
        status_row = status_row.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green));
    }
    status_row = status_row.child(
        kui_ui::text_el(ui, status_lbl)
            .text_size(11.0)
            .text_color(if connected { p.green_ink } else { p.muted })
            .truncate()
    );

    kui_ui::div(ui)
        .flex_1()
        .min_w(148.0)
        .p(10.0)
        .rounded(8.0)
        .bg(tile_bg)
        .border_1()
        .border_color(tile_border)
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(5.0)
                        .child(kui::pro_icon(ui, lead_ic, 13.5, if connected { accent_col } else { p.muted }))
                        .child(
                            kui_ui::text_el(ui, title_s)
                                .text_size(12.5)
                                .font_medium()
                                .text_color(p.strong)
                                .truncate()
                        )
                )
                .child(sw_el)
        )
        .child(kui_ui::text_el(ui, sub_s).text_size(11.0).text_color(p.muted).truncate())
        .child(
            kui_ui::div(ui)
                .w_full()
                .px_pad(6.0)
                .py_pad(3.0)
                .rounded(5.0)
                .bg(p.chip)
                .child(kui_ui::text_el(ui, scopes).text_size(10.5).text_color(p.text).truncate())
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .pt(2.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(status_row)
                .child(act_btn)
        )
}

fn render_integration_picker(st: IntegrationPicker&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(st.id);
    let now = kui_ui::now_secs();
    let zh = ui.chinese;

    let card_w = min(660.0, max(280.0, ui.viewport_w - 28.0));
    let stacked = card_w < 560.0;
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { kui_ui::rgb(0xffffff) };
    let card_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };
    let pill_fill = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let soft_surface = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.025) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.018) };
    let accent_col = if p.dark { kui_ui::rgb(0x4fb0fe) } else { kgpui::hsla(214.0 / 360.0, 1.0, 0.44, 0.77) };
    let card_sh = kui_ui::box_shadow(
        kgpui::black().opacity(if p.dark { 0.42 } else { 0.12 }),
        kui_ui::point(0.0, 14.0),
        34.0,
        -4.0,
    );

    if st.loading {
        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .flex_row()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .w(card_w)
                    .rounded(12.0)
                    .bg(card_bg)
                    .border_1()
                    .border_color(p.line)
                    .shadow(card_sh)
                    .overflow_hidden()
                    .flex_col()
                    .child(
                        kui_ui::div(ui)
                            .h(48.0)
                            .px_pad(12.0)
                            .border_b_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .gap(8.0)
                            .child(kui::pro_skeleton_bar(ui, 78.0, 20.0))
                            .child(kui::pro_skeleton_bar(ui, 200.0, 14.0))
                    )
                    .child(
                        kui_ui::div(ui)
                            .h(368.0)
                            .p(12.0)
                            .flex_row()
                            .gap(12.0)
                            .child(kui::pro_skeleton_bar(ui, 240.0, 340.0))
                            .child(kui::pro_skeleton_bar(ui, max(120.0, card_w - 276.0), 340.0))
                    )
            );
    }

    if st.empty {
        return kui_ui::div(ui)
            .id_u64(base)
            .w_full()
            .flex_row()
            .justify_center()
            .child(
                kui_ui::div(ui)
                    .w(card_w)
                    .rounded(10.0)
                    .bg(card_bg)
                    .border_1()
                    .border_color(p.line)
                    .child(kui::pro_empty_state(
                        ui,
                        kui::ProIcon.Link,
                        kui::tr(ui, "No integrations available", "暂无可用集成"),
                        kui::tr(
                            ui,
                            "Enable workspace connectors to link SaaS tools from the command menu.",
                            "启用工作区连接器后即可在命令面板中绑定第三方服务。",
                        ),
                    ))
            );
    }

    // Initialize search editor
    let search_eid = kui_ui::eid_child(base, "picker-search");
    let ph = kui::tr(ui, "Search integrations…", "搜索集成服务…");
    if !st.initialized {
        st.editor = kui::Editor { id: search_eid, mode: kui::InputMode.Search, placeholder: ph, .. };
        st.started_at = now;
        st.selected_idx = 0;
        st.initialized = true;
    } else {
        st.editor.placeholder = ph;
    }

    let search_hit_eid = kui_ui::eid_child(base, "search-hit");
    let back_eid = kui_ui::eid_child(base, "back-btn");
    if ui.was_clicked(search_hit_eid) {
        ui.focused_eid = search_eid;
    }

    let edit_ev = kui::handle_input(st.editor, ui);
    var query_buf: u8[>..] = [];
    let q_raw = kui::text_value(st.editor);
    if q_raw.len > 0 { query_buf.append(q_raw); }
    let q_trimmed = trim_spaces(query_buf);

    let services = build_default_services(ui, st);

    // Partition visible services into connected vs available
    var conn_idxs: i64[10] = [0; 10];
    var conn_len: i64 = 0;
    var avail_idxs: i64[10] = [0; 10];
    var avail_len: i64 = 0;
    var total_connected: i64 = 0;

    for i in 0..10 {
        let s = services[i];
        let is_c = s.workspace_connected || s.personal_connected;
        if is_c { total_connected += 1; }
        let matched = q_trimmed.len == 0
            || contains_ci_str(s.name, q_trimmed)
            || contains_ci_str(s.category, q_trimmed)
            || contains_ci_str(s.domain, q_trimmed)
            || contains_ci_str(s.description, q_trimmed);
        if matched {
            if is_c {
                conn_idxs[conn_len] = i;
                conn_len += 1;
            } else {
                avail_idxs[avail_len] = i;
                avail_len += 1;
            }
        }
    }

    // Combined visible order
    var vis_order: i64[10] = [0; 10];
    var vis_len: i64 = 0;
    for k in 0..conn_len { vis_order[vis_len] = conn_idxs[k]; vis_len += 1; }
    for k in 0..avail_len { vis_order[vis_len] = avail_idxs[k]; vis_len += 1; }

    // Ensure selected_idx is in visible order when searching
    if vis_len > 0 {
        var found_sel = false;
        for k in 0..vis_len {
            if vis_order[k] == st.selected_idx { found_sel = true; break; }
        }
        if !found_sel { st.selected_idx = vis_order[0]; }
    }

    // Handle left-list row clicks
    for i in 0..10 {
        let row_eid = kui_ui::eid_index(kui_ui::eid_child(base, "svc-row"), i);
        if ui.was_clicked(row_eid) {
            st.selected_idx = i;
        }
    }

    // Handle keyboard shortcuts (ArrowUp, ArrowDown, Enter, Escape, Cmd+/)
    if edit_ev == kui::EditEvent.Submitted {
        let idx = max(0, min(9, st.selected_idx));
        if st.ws_conn[idx] || st.ps_conn[idx] {
            st.ws_conn[idx] = false;
            st.ps_conn[idx] = false;
        } else {
            st.ws_conn[idx] = true;
        }
    }
    for ei in 0..ui.events.len {
        let ev = ui.events[ei];
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            let cmd = ev.meta || ev.ctrl;
            if cmd && k == "/" {
                ui.focused_eid = search_eid;
            } else if k == "ArrowUp" && vis_len > 0 {
                var cur_pos: i64 = 0;
                for m in 0..vis_len { if vis_order[m] == st.selected_idx { cur_pos = m; break; } }
                st.selected_idx = vis_order[(cur_pos + vis_len - 1) % vis_len];
            } else if k == "ArrowDown" && vis_len > 0 {
                var cur_pos: i64 = 0;
                for m in 0..vis_len { if vis_order[m] == st.selected_idx { cur_pos = m; break; } }
                st.selected_idx = vis_order[(cur_pos + 1) % vis_len];
            } else if k == "Enter" && ui.focused_eid != search_eid {
                let idx = max(0, min(9, st.selected_idx));
                if st.ws_conn[idx] || st.ps_conn[idx] {
                    st.ws_conn[idx] = false;
                    st.ps_conn[idx] = false;
                } else {
                    st.ws_conn[idx] = true;
                }
            } else if k == "Escape" && query_buf.len > 0 {
                kui::set_text(st.editor, "");
            }
        }
    }

    // Re-read services after potential toggle so counts & tiles match immediately
    let cur_services = build_default_services(ui, st);
    let sel_idx = max(0, min(9, st.selected_idx));
    let active_svc = cur_services[sel_idx];

    // Compute gliding pill Y inside left list (header=30px, row=44px)
    var target_pill_y: f32 = 30.0;
    var scan_y: f32 = 0.0;
    if conn_len > 0 {
        scan_y += 30.0;
        for k in 0..conn_len {
            if conn_idxs[k] == sel_idx { target_pill_y = scan_y; }
            scan_y += 44.0;
        }
    }
    if avail_len > 0 {
        scan_y += 30.0;
        for k in 0..avail_len {
            if avail_idxs[k] == sel_idx { target_pill_y = scan_y; }
            scan_y += 44.0;
        }
    }
    let pill_sid = kui_ui::eid_child(base, "svc-pill-slide");
    var pill_y = target_pill_y;
    var pill_anim = false;
    {
        let ps .= ui.state_of(pill_sid);
        if !ps.initialized {
            ps.primary_slide.reset(target_pill_y);
            ps.initialized = true;
        } else {
            ps.primary_slide.duration(target_pill_y, 0.22, rm);
        }
        let pv, pa = ps.primary_slide.value(rm);
        pill_y = pv;
        pill_anim = pa;
    }
    if pill_anim { ui.request_animation_frame(); }

    // Top search bar
    let ed_focused = ui.focused_eid == search_eid;
    var ed_el = kui_ui::div(ui)
        .id_u64(search_eid)
        .role(kgpui::Role.SearchInput)
        .aria_label(kui::tr(ui, "Search integrations", "搜索集成服务"))
        .tab_index(0)
        .flex_1()
        .min_w(0.0)
        .h(22.0)
        .flex_row()
        .items_center()
        .cursor_text();
    if query_buf.len == 0 {
        ed_el = ed_el.child(kui_ui::text_el(ui, ph).text_size(13.0).text_color(p.muted).truncate());
    } else {
        ed_el = ed_el.child(kui_ui::text_el(ui, query_buf).text_size(13.0).text_color(p.ink).truncate());
    }
    if ed_focused {
        ed_el = ed_el.child(kui_ui::div(ui).w(1.5).h(15.0).ml(1.0).flex_none().bg(p.primary));
    }

    var search_hit = kui_ui::div(ui)
        .id_u64(search_hit_eid)
        .flex_1()
        .min_w(0.0)
        .h_full()
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .px_pad(6.0)
                .py_pad(2.0)
                .flex_none()
                .rounded(5.0)
                .bg(pill_fill)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Integrations", "集成"))
                        .text_size(12.0)
                        .font_medium()
                        .text_color(p.text)
                        .whitespace_nowrap()
                )
        )
        .child(ed_el);
    if !stacked {
        search_hit = search_hit.child(render_kbd(ui, "⌘/", p));
    }

    var top_bar = kui_ui::div(ui)
        .w_full()
        .h(48.0)
        .flex_none()
        .pl(10.0)
        .pr(12.0)
        .border_b_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(6.0);
    if st.show_back {
        top_bar = top_bar.child(
            kui_ui::div(ui)
                .id_u64(back_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Back", "返回上级"))
                .tab_index(0)
                .size(28.0)
                .flex_none()
                .rounded(6.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui_ui::svg_el(ui, ICON_BACK, 16.0, 16.0, p.muted))
        );
    }
    top_bar = top_bar.child(search_hit);

    // Left scrollable list
    var list_inner = kui_ui::div(ui).relative().w_full().flex_col();
    if vis_len > 0 {
        list_inner = list_inner.child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .right(0.0)
                .top(pill_y)
                .h(44.0)
                .rounded(6.0)
                .bg(pill_fill)
        );
    } else {
        var empty_q: u8[>..] = [];
        empty_q.append(kui::tr(ui, "No services matching", "未找到匹配服务"));
        empty_q.append(" “");
        empty_q.append(q_trimmed);
        empty_q.append("”");
        list_inner = list_inner.child(
            kui_ui::div(ui)
                .px_pad(10.0)
                .py_pad(18.0)
                .child(kui_ui::text_el(ui, empty_q).text_size(13.0).text_color(p.muted))
        );
    }

    // Connected section
    if conn_len > 0 {
        let raw_c = kui::tr(ui, "Connected", "已连接");
        var head_c: u8[>..] = [];
        if zh { head_c.append(raw_c); } else { to_ascii_upper_into(raw_c, head_c); }
        list_inner = list_inner.child(
            kui_ui::div(ui)
                .w_full()
                .h(30.0)
                .pt(10.0)
                .pb(4.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, head_c).text_size(10.0).font_medium().text_color(p.muted).whitespace_nowrap())
        );
        for k in 0..conn_len {
            let idx = conn_idxs[k];
            let svc = cur_services[idx];
            let is_sel = idx == sel_idx;
            let both_c = svc.workspace_connected && svc.personal_connected;
            let row_eid = kui_ui::eid_index(kui_ui::eid_child(base, "svc-row"), idx);

            var dots = kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(3.0)
                .child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.green));
            if both_c {
                dots = dots.child(kui_ui::div(ui).size(6.0).rounded_full().bg(p.blue));
            }

            var name_el = kui_ui::text_el(ui, svc.name).text_size(13.0).text_color(p.ink).truncate();
            if is_sel { name_el = name_el.font_medium(); }

            var row = kui_ui::div(ui)
                .id_u64(row_eid)
                .role(kgpui::Role.ListItem)
                .aria_label(svc.name)
                .w_full()
                .h(44.0)
                .px_pad(8.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .cursor_pointer()
                .child(render_service_tile(ui, svc.app_mark, 26.0, p))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .child(name_el)
                        .child(kui_ui::text_el(ui, svc.category).text_size(11.5).text_color(p.muted).truncate())
                )
                .child(dots);
            if !is_sel { row = row.hover_bg(p.hover.opacity(0.45)); }
            list_inner = list_inner.child(row);
        }
    }

    // Available section
    if avail_len > 0 {
        let raw_a = kui::tr(ui, "Available", "可连接");
        var head_a: u8[>..] = [];
        if zh { head_a.append(raw_a); } else { to_ascii_upper_into(raw_a, head_a); }
        list_inner = list_inner.child(
            kui_ui::div(ui)
                .w_full()
                .h(30.0)
                .pt(10.0)
                .pb(4.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, head_a).text_size(10.0).font_medium().text_color(p.muted).whitespace_nowrap())
        );
        for k in 0..avail_len {
            let idx = avail_idxs[k];
            let svc = cur_services[idx];
            let is_sel = idx == sel_idx;
            let row_eid = kui_ui::eid_index(kui_ui::eid_child(base, "svc-row"), idx);

            var name_el = kui_ui::text_el(ui, svc.name).text_size(13.0).text_color(p.ink).truncate();
            if is_sel { name_el = name_el.font_medium(); }

            var row = kui_ui::div(ui)
                .id_u64(row_eid)
                .role(kgpui::Role.ListItem)
                .aria_label(svc.name)
                .w_full()
                .h(44.0)
                .px_pad(8.0)
                .rounded(6.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .cursor_pointer()
                .child(render_service_tile(ui, svc.app_mark, 26.0, p))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .child(name_el)
                        .child(kui_ui::text_el(ui, svc.category).text_size(11.5).text_color(p.muted).truncate())
                );
            if !is_sel { row = row.hover_bg(p.hover.opacity(0.45)); }
            list_inner = list_inner.child(row);
        }
    }

    var left_pane = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(base, "svc-list-scroll"))
        .min_h(0.0)
        .px_pad(6.0)
        .pb(6.0)
        .overflow_y_scroll()
        .child(list_inner);
    if stacked {
        left_pane = left_pane.w_full().h(160.0).flex_none().border_b_1().border_color(p.line);
    } else {
        left_pane = left_pane.w(236.0).flex_none().h_full().border_r_1().border_color(p.line);
    }

    // Right detail pane
    let is_conn = st.ws_conn[sel_idx] || st.ps_conn[sel_idx];
    if is_conn && !rm {
        ui.request_animation_frame();
    }
    let ring_stroke = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.06) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.06) };
    let banner_w = max(200.0, card_w - (if stacked { 20.0 } else { 256.0 }));
    let elapsed = max(0.0, (now - st.started_at) as f32);

    let art_banner = kui_ui::div(ui)
        .relative()
        .h(88.0)
        .ml(10.0)
        .mr(10.0)
        .mt(10.0)
        .flex_none()
        .rounded(8.0)
        .bg(soft_surface)
        .border_1()
        .border_color(p.line)
        .overflow_hidden()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(16.0)
        .child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_row()
                .items_center()
                .justify_center()
                .child(build_rings_canvas(ui, banner_w, 88.0, is_conn, rm, elapsed, ring_stroke, accent_col))
        )
        .child(
            kui_ui::div(ui)
                .relative()
                .size(42.0)
                .flex_none()
                .rounded(10.0)
                .bg(kui_ui::rgb(0x171717))
                .border_1()
                .border_color(kgpui::hsla(0.0, 0.0, 1.0, 0.12))
                .shadow_sm()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::kense_mark(ui, 22.0, true))
        )
        .child(
            kui_ui::div(ui)
                .relative()
                .size(28.0)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::svg_el(ui, ICON_SYNC, 16.0, 16.0, if is_conn { accent_col } else { p.faint }))
        )
        .child(
            kui_ui::div(ui)
                .relative()
                .shadow_sm()
                .child(render_service_tile(ui, active_svc.app_mark, 42.0, p))
        );

    var pair_title: u8[>..] = [];
    pair_title.append(st.app_name);
    pair_title.append(" + ");
    pair_title.append(active_svc.name);

    var domain_row = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(6.0)
        .child(kui_ui::text_el(ui, active_svc.domain).text_size(12.0).text_color(p.muted));
    if is_conn {
        domain_row = domain_row.child(
            kui_ui::div(ui)
                .px_pad(5.0)
                .py_pad(1.0)
                .rounded(4.0)
                .bg(p.green_soft)
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Active", "已启用"))
                        .text_size(11.0)
                        .font_medium()
                        .text_color(p.green_ink)
                        .whitespace_nowrap()
                )
        );
    }

    var ws_val = st.ws_conn[sel_idx];
    var ps_val = st.ps_conn[sel_idx];
    let ws_tile = render_scope_tile(
        ui, base, sel_idx, active_svc.name, ConnectionTarget.Workspace, ws_val,
        active_svc.workspace_scopes, kui::ProIcon.Building, p, soft_surface, accent_col, rm,
    );
    let ps_tile = render_scope_tile(
        ui, base, sel_idx, active_svc.name, ConnectionTarget.Personal, ps_val,
        active_svc.personal_scopes, kui::ProIcon.User, p, soft_surface, accent_col, rm,
    );
    st.ws_conn[sel_idx] = ws_val;
    st.ps_conn[sel_idx] = ps_val;

    let tiles_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .gap(8.0)
        .child(ws_tile)
        .child(ps_tile);

    let explore_lbl = kui::tr(ui, "Explore integration", "查看集成详情");
    let explore_eid = kui_ui::eid_index(kui_ui::eid_child(base, "explore-svc"), sel_idx);

    var detail_scroll = kui_ui::div(ui)
        .id_u64(kui_ui::eid_index(kui_ui::eid_child(base, "detail-scroll"), sel_idx))
        .flex_1()
        .min_h(0.0)
        .w_full()
        .overflow_y_scroll()
        .px_pad(14.0)
        .pt(10.0)
        .pb(12.0)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, pair_title).text_size(14.5).font_medium().text_color(p.strong).truncate())
                .child(domain_row)
        )
        .child(kui_ui::text_el(ui, active_svc.description).text_size(12.5).text_color(p.text))
        .child(tiles_row);

    if !stacked {
        detail_scroll = detail_scroll.child(
            kui_ui::div(ui)
                .w_full()
                .flex_col()
                .gap(4.0)
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(7.0)
                        .child(kui_ui::div(ui).mt(2.0).flex_none().child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.muted)))
                        .child(kui_ui::text_el(ui, active_svc.cap1).flex_1().min_w(0.0).text_size(12.0).text_color(p.text))
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(7.0)
                        .child(kui_ui::div(ui).mt(2.0).flex_none().child(kui::pro_icon(ui, kui::ProIcon.Check, 13.0, p.muted)))
                        .child(kui_ui::text_el(ui, active_svc.cap2).flex_1().min_w(0.0).text_size(12.0).text_color(p.text))
                )
        );
    }

    detail_scroll = detail_scroll.child(
        kui_ui::div(ui)
            .pt(2.0)
            .flex_row()
            .items_center()
            .child(
                kui_ui::div(ui)
                    .id_u64(explore_eid)
                    .role(kgpui::Role.Button)
                    .aria_label(explore_lbl)
                    .tab_index(0)
                    .h(27.0)
                    .pl(10.0)
                    .pr(6.0)
                    .flex_none()
                    .rounded(6.0)
                    .bg(p.card)
                    .hover_bg(p.hover)
                    .border_1()
                    .border_color(p.line_strong)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, explore_lbl).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
                    .child(kui_ui::svg_el(ui, ICON_CHEVRON_R, 14.0, 16.0, p.muted))
            )
    );

    var right_pane = kui_ui::div(ui)
        .flex_1()
        .min_w(0.0)
        .min_h(0.0)
        .h_full()
        .overflow_hidden()
        .flex_col();
    if !stacked {
        right_pane = right_pane.child(art_banner);
    }
    right_pane = right_pane.child(detail_scroll);

    // Body container (scrollable list strictly clipped above the bottom connection status footer)
    let desk_body_h = min(396.0, max(260.0, ui.viewport_h - 164.0));
    var body = kui_ui::div(ui).w_full().flex_1().min_h(0.0).overflow_hidden();
    if stacked {
        body = body.flex_col().h(min(440.0, max(280.0, ui.viewport_h - 160.0)));
    } else {
        body = body.flex_row().h(desk_body_h);
    }
    body = body.child(left_pane).child(right_pane);

    // Recompute live total_connected after possible toggle this frame
    var live_conn: i64 = 0;
    for i in 0..10 {
        if st.ws_conn[i] || st.ps_conn[i] { live_conn += 1; }
    }
    var cnt_buf: u8[>..] = [];
    if zh {
        cnt_buf.append("已连接 ");
        cnt_buf.append(str(live_conn));
        cnt_buf.append(" / 10 项");
    } else {
        cnt_buf.append(str(live_conn));
        cnt_buf.append(" of 10 connected");
    }

    var footer = kui_ui::div(ui)
        .w_full()
        .h(40.0)
        .flex_none()
        .bg(card_bg)
        .px_pad(12.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(kui_ui::div(ui).size(6.0).rounded(2.0).bg(p.green))
                .child(kui_ui::text_el(ui, cnt_buf).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );

    if !stacked {
        footer = footer.child(
            kui_ui::div(ui)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(6.0)
                .child(render_kbd(ui, "↑", p))
                .child(render_kbd(ui, "↓", p))
                .child(kui_ui::text_el(ui, kui::tr(ui, "to move", "切换")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                .child(render_kbd(ui, "↵", p))
                .child(kui_ui::text_el(ui, kui::tr(ui, "to switch", "启停")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );
    }

    kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .px_pad(14.0)
        .py_pad(12.0)
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .w(card_w)
                .rounded(12.0)
                .bg(card_bg)
                .border_1()
                .border_color(card_border)
                .shadow(card_sh)
                .overflow_hidden()
                .flex_col()
                .child(top_bar)
                .child(body)
                .child(footer)
        )
}

var g_picker = IntegrationPicker { id: "integration-picker", .. };

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_integration_picker(g_picker, ui)
}
